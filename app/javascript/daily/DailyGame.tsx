import React, { useCallback, useEffect, useRef, useState } from 'react'
import { EMPTY_CARDS, isRankedRun, keepRun, readSave, useDailyGame, writeSave, type RankedRun } from '../hooks/useDailyGame'
import { useOtherDailyDone, PRACTICE_LINK } from '../hooks/useOtherDailyDone'
import Board from '../components/Board'
import GameLayout from '../components/GameLayout'
import SidePanel from '../components/SidePanel'
import Toast from '../components/Toast'
import { Hud, HudChip, HudDivider, HudStat } from '../components/Hud'
import { useGameMenu } from '../components/GameMenu'
import ScoreValue from '../components/ScoreValue'
import { useSound } from '../components/SoundProvider'
import { SoloTimer } from '../solitaire/SolitaireHud'
import DailyPanel from './DailyPanel'
import SubmissionNote from './SubmissionNote'
import DailyCard, { primaryButton } from './DailyCard'
import { Challenge, StartCard, StartStage } from './StartNotes'
import { missMessage, newToRules } from '../rules/Tour'
import { autoCompletePick, twoCardModeOn, THIRD_CARD_MISSING } from '../lib/two_card_mode'
import { seconds, track } from '../lib/analytics'
import { dailyShareLink } from '../lib/daily'
import { applySoloClaim, isRoundOver, restoreSoloDeal, startSoloDeal } from '../lib/solo_deal'
import {
  fetchDailyStatus,
  getPlayerDisplayName,
  nameDailyScore,
  reportSoloProgress,
  PROGRESS_SYNC_EVERY,
  startDailyGame,
  submitSoloScore,
  type ClaimEvent
} from '../lib/solo_api'

const START_LINES: [string, string] = ['Same deal for everyone today.', 'One try, against the clock.']

type DailyRun = RankedRun & {
  seed: number
  board: number[]
  deck: number[]
  rngState: number
  events: ClaimEvent[]
}

const isCard = (id: unknown) => Number.isInteger(id) && (id as number) >= 1 && (id as number) <= 81

function isRun(value: unknown): value is DailyRun {
  if (!isRankedRun(value)) return false
  const run = value as DailyRun
  return (
    Number.isFinite(run.seed) &&
    Array.isArray(run.board) &&
    Array.isArray(run.deck) &&
    [...run.board, ...run.deck].every(isCard) &&
    Number.isFinite(run.rngState) &&
    Array.isArray(run.events)
  )
}

// Stored under `ranked` so runs saved before practice was removed still load.
function loadRun(): DailyRun | null {
  const ranked = (readSave('daily') as { ranked?: unknown } | null)?.ranked
  return isRun(ranked) && keepRun(ranked) ? ranked : null
}

const DailyGame: React.FC = () => {
  const { playSelection, playSet } = useSound()
  const progressSentRef = useRef<{ gameId: string; sets: number } | null>(null)
  const [newPlayer] = useState(newToRules)

  const syncProgress = (current: DailyRun) => {
    const sets = current.events.length
    if (sets === 0) return
    const sent = progressSentRef.current
    if (sent?.gameId === current.gameId && sent.sets >= sets) return
    progressSentRef.current = { gameId: current.gameId, sets }
    reportSoloProgress(current.gameId, current.events)
  }

  const {
    panel, run, runRef, putRun, status, statusError, refreshStatus, starting, setStarting, clockPending, setClockPending,
    submitting, submit, selectedCards, setSelectedCards, autoReveal, claimAnimationKey, bumpClaims, playerId, shared,
    isPlaying, share, shareNote, goToToday, finishedRun, staleRun, result, streak, number, onNameScore,
    toast, rejectedCards, showToast, dismissToast, flashRejection, clearRejection
  } = useDailyGame<DailyRun>({
    kind: 'daily',
    load: loadRun,
    store: next => writeSave('daily', { ranked: next }),
    setsFound: current => current.events.length,
    fetchStatus: fetchDailyStatus,
    send: finished => submitSoloScore({
      game_id: finished.gameId,
      elapsed_ms: finished.elapsedMs,
      events: finished.events,
      misses: finished.misses,
      display_name: getPlayerDisplayName()
    }),
    nameRun: nameDailyScore,
    shareLinkFor: dailyShareLink,
    onLeave: syncProgress
  })

  const begin = async () => {
    if (starting) return
    setStarting(true)
    setSelectedCards(EMPTY_CARDS)
    clearRejection()
    const started = await startDailyGame()
    setStarting(false)
    if (started === 'already_played') {
      showToast('You’ve already played today’s deal', 'error')
      refreshStatus()
      return
    }
    if (!started) {
      showToast('Couldn’t load today’s deal. Check your connection.', 'error')
      return
    }

    const deal = startSoloDeal(started.seed)
    const resumed = started.resumed === true
    const events: ClaimEvent[] = []
    for (const event of resumed ? started.events ?? [] : []) {
      if (!applySoloClaim(deal, event.cards).ok) break
      events.push(event)
    }
    const lastMs = events[events.length - 1]?.t_ms ?? 0
    // A resumed run keeps the clock it started with.
    const startedAtMs = resumed && started.started_at ? Math.min(Date.parse(started.started_at), Date.now() - lastMs) : Date.now()
    const finished = resumed && isRoundOver(deal)
    const next: DailyRun = {
      date: started.date,
      number: started.number,
      gameId: started.game_id,
      seed: started.seed,
      board: deal.board,
      deck: deal.deck,
      rngState: deal.rng.getState(),
      status: finished ? 'finished' : 'playing',
      startedAtMs,
      elapsedMs: lastMs,
      events,
      misses: 0,
      ...(finished ? { submission: 'pending' as const } : {}),
      ...(shared?.number === started.number ? { rivalMs: shared.elapsed_ms } : {})
    }
    putRun(next)
    if (finished) void submit(next)
    else if (!resumed) setClockPending(true)
    track('game_start', { mode: 'daily', ranked: true, ...(resumed ? { resumed } : {}) })
  }

  const claimSet = (cardIds: number[], thirdCardMissing = false, atMs = Date.now()) => {
    const current = runRef.current
    if (!current || current.status !== 'playing') return

    // Sorted, like the solo game: the server replays claims in this order.
    const sortedCards = [...cardIds].sort((a, b) => a - b)
    const deal = restoreSoloDeal(current.board, current.deck, current.rngState)
    const result = thirdCardMissing ? { ok: false as const, error: THIRD_CARD_MISSING } : applySoloClaim(deal, sortedCards)
    setSelectedCards(EMPTY_CARDS)
    if (!result.ok) {
      putRun({ ...current, misses: current.misses + 1 })
      showToast(missMessage(result.error), 'error')
      flashRejection(cardIds)
      return
    }

    const tMs = atMs - current.startedAtMs
    const events: ClaimEvent[] = [...current.events, { type: 'claim', cards: sortedCards, t_ms: tMs }]
    const finished = isRoundOver(deal)
    const next: DailyRun = {
      ...current,
      board: deal.board,
      deck: deal.deck,
      rngState: deal.rng.getState(),
      events,
      elapsedMs: tMs,
      status: finished ? 'finished' : 'playing',
      submission: finished ? 'pending' : current.submission
    }
    putRun(next)
    if (!finished && events.length % PROGRESS_SYNC_EVERY === 0) syncProgress(next)
    bumpClaims()
    playSet()

    if (events.length === 1) track('first_set', { mode: 'daily', seconds: seconds(tMs) })
    if (events.length === 10) track('set_10', { mode: 'daily', seconds: seconds(tMs) })
    if (!finished) {
      showToast('Set found!', 'success')
      return
    }

    track('game_complete', {
      mode: 'daily',
      seconds: seconds(tMs),
      misses: next.misses,
      sets: events.length,
      ranked: true
    })
    void submit(next)
  }

  // The reveal's timer claims with whatever state is current by then.
  const claimRef = useRef(claimSet)
  claimRef.current = claimSet

  const handleCardClick = (cardId: number) => {
    if (!run || run.status !== 'playing' || clockPending || starting || autoReveal.revealing) return
    const picked = selectedCards.includes(cardId)
      ? selectedCards.filter(id => id !== cardId)
      : selectedCards.length < 3
        ? [...selectedCards, cardId]
        : selectedCards
    const pick = autoCompletePick(picked, run.board, twoCardModeOn(getPlayerDisplayName()))
    if (pick.cards.length > selectedCards.length && pick.cards.length < 3 && !pick.missing) playSelection()
    setSelectedCards(pick.cards.length ? pick.cards : EMPTY_CARDS)
    if (pick.filled !== null) {
      const atMs = Date.now()
      autoReveal.reveal(pick.cards, pick.filled, () => claimRef.current(pick.cards, false, atMs), true)
    } else if (pick.cards.length === 3 || pick.missing) claimSet(pick.cards, pick.missing)
  }

  const handleCardClickRef = useRef(handleCardClick)
  handleCardClickRef.current = handleCardClick
  const onCardClick = useCallback((cardId: number) => handleCardClickRef.current(cardId), [])

  const toastNode = toast && <Toast message={toast} onClose={dismissToast} />
  const playing = starting || run?.status === 'playing'

  const resumable = Boolean(status?.me.attempted && status.me.resumable)
  const showCard = !playing && Boolean(result || (status?.me.attempted && !resumable))
  // The card has the leaderboard in it already.
  useGameMenu(showCard ? [] : [{ label: 'Leaderboard', onSelect: panel.toggle }])
  const puzzleDone = useOtherDailyDone('puzzle', showCard)

  // Once today's try is used, the Daily Deal is a result card, not a game.
  if (showCard) {
    return (
      <>
        {toastNode}
        <DailyCard
          number={result?.number ?? status!.number}
          result={result}
          streak={streak}
          note={finishedRun && !submitting && <SubmissionNote submission={finishedRun.submission} onRetry={() => void submit(finishedRun)} />}
          submitting={submitting}
          status={status}
          statusError={statusError}
          onRetryStatus={refreshStatus}
          playerId={playerId}
          onShare={result ? () => void share(result) : undefined}
          shareNote={shareNote}
          onNextDeal={goToToday}
          stale={staleRun}
          onNameScore={onNameScore}
          next={puzzleDone ? PRACTICE_LINK : undefined}
          rivalMs={finishedRun && !staleRun ? finishedRun.rivalMs : undefined}
        />
      </>
    )
  }

  let overlay: { label: string; content: React.ReactNode } | null = null
  if (playing) {
    overlay = null
  } else if (status) {
    overlay = {
      label: `Daily Deal #${status.number}`,
      content: (
        <StartCard
          challenge={shared && !status.me.attempted && <Challenge shared={shared} number={status.number} name="Daily Deal" />}
          lines={resumable ? ['Pick up where you left off.', 'Your clock kept running.'] : START_LINES}
          action={resumable ? 'Continue' : 'Start'}
          onStart={() => void begin()}
          starting={starting}
          streak={streak}
          offerRules={newPlayer && !resumable}
        />
      )
    }
  } else {
    overlay = {
      label: 'Daily Deal',
      content: statusError ? (
        <>
          <p role="status" className="mt-2 text-sm text-neutral-700 dark:text-neutral-200">Couldn’t load today’s deal.</p>
          <button type="button" onClick={refreshStatus} className={`${primaryButton} mt-4 w-full`}>Try again</button>
        </>
      ) : (
        <>
          <p role="status" className="sr-only">Loading today’s deal…</p>
          <StartCard lines={START_LINES} onStart={() => void begin()} starting={starting} streak={0} offerRules={newPlayer} loading />
        </>
      )
    }
  }

  const chip = starting
    ? null
    : number !== undefined
      ? { label: `Daily Deal #${number}`, tone: 'neutral' as const }
      : null

  return (
    <>
      {toastNode}

      <GameLayout
        cover={overlay && <StartStage label={overlay.label}>{overlay.content}</StartStage>}
        hud={
          // Before a run the strip is only its room: the start card names the deal, and there's no clock yet.
          <Hud>
            {playing && (
              <>
                <SoloTimer
                  startedAtMs={run?.startedAtMs ?? 0}
                  elapsedMs={run?.status === 'finished' ? run.elapsedMs : 0}
                  running={isPlaying}
                  loading={!run || starting}
                />
                {chip && <HudChip tone={chip.tone}>{chip.label}</HudChip>}
                {run && !starting && (
                  <>
                    <HudDivider />
                    <HudStat value={run.deck.length} label="cards left" shortLabel="left" />
                    <HudStat
                      value={<ScoreValue value={run.events.length} animationKey={claimAnimationKey} />}
                      label={run.events.length === 1 ? 'set found' : 'sets found'}
                      shortLabel={run.events.length === 1 ? 'set' : 'sets'}
                    />
                  </>
                )}
              </>
            )}
          </Hud>
        }
        board={
          <Board
            cards={run && !starting ? run.board : EMPTY_CARDS}
            selectedCards={selectedCards}
            rejectedCards={rejectedCards}
            completedCards={autoReveal.cards}
            autoFilledCard={autoReveal.filled}
            completedLeaving={autoReveal.leaving}
            onCardClick={onCardClick}
            claiming={clockPending}
            loading={starting}
            gameOver={overlay !== null}
            resumes
          />
        }
        panel={
          <SidePanel open={panel.open} onClose={() => panel.setOpen(false)} title="Leaderboard" isDesktop={panel.isDesktop}>
            <DailyPanel status={status} error={statusError} onRetry={refreshStatus} playerId={playerId} />
          </SidePanel>
        }
      />
    </>
  )
}

export default DailyGame
