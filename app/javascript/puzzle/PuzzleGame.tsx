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
import DailyPanel from '../daily/DailyPanel'
import SubmissionNote from '../daily/SubmissionNote'
import DailyCard, { primaryButton } from '../daily/DailyCard'
import { Challenge, StartCard, StartStage } from '../daily/StartNotes'
import { missMessage, newToRules } from '../rules/Tour'
import FoundSets from './FoundSets'
import { seconds, track } from '../lib/analytics'
import config from '../../../config/daily.json'
import { puzzleShareLink } from '../lib/daily'
import { getSavedName } from '../lib/player_name'
import { isSet } from '../lib/rules'
import { autoCompletePick, twoCardModeOn, THIRD_CARD_MISSING } from '../lib/two_card_mode'
import {
  fetchPuzzleStatus,
  finishPuzzle,
  namePuzzleRun,
  reportPuzzleProgress,
  startPuzzle,
  type PuzzleClaim
} from '../lib/puzzle_api'

const SET_COUNT = config.puzzle_set_count
const MODE = 'puzzle'
const START_LINES: [string, string] = ['12 cards. 6 sets. Find them all.', 'One try, against the clock.']

type PuzzleRun = RankedRun & {
  cards: number[]
  found: PuzzleClaim[]
  /** Every attempt in order: h(it) or m(iss), for the share grid. */
  attempts?: string
}

const sameSet = (a: number[], b: number[]) => a.length === b.length && a.every((card, index) => card === b[index])

function isRun(value: unknown): value is PuzzleRun {
  if (!isRankedRun(value)) return false
  const run = value as PuzzleRun
  return Array.isArray(run.cards) && run.cards.length === config.puzzle_card_count && Array.isArray(run.found)
}

function loadRun(): PuzzleRun | null {
  const run = readSave('puzzle')
  return isRun(run) && keepRun(run) ? run : null
}

const PuzzleGame: React.FC = () => {
  const { playSelection, playSet } = useSound()
  const [newPlayer] = useState(newToRules)
  const {
    panel, run, runRef, putRun, status, statusError, refreshStatus, starting, setStarting, clockPending, setClockPending,
    submitting, submit, selectedCards, setSelectedCards, autoReveal, claimAnimationKey, bumpClaims, playerId, shared,
    isPlaying, share, shareNote, goToToday, finishedRun, staleRun, result, streak, number, onNameScore,
    toast, rejectedCards, showToast, dismissToast, flashRejection, clearRejection
  } = useDailyGame<PuzzleRun>({
    kind: MODE,
    load: loadRun,
    store: next => writeSave(MODE, next),
    setsFound: current => current.found.length,
    fetchStatus: fetchPuzzleStatus,
    send: finished => finishPuzzle({
      game_id: finished.gameId,
      elapsed_ms: finished.elapsedMs,
      claims: finished.found,
      misses: finished.misses,
      attempts: finished.attempts,
      display_name: getSavedName()
    }),
    nameRun: namePuzzleRun,
    shareLinkFor: puzzleShareLink,
    fallbackMarks: finished => finished.attempts
  })

  const begin = async () => {
    if (starting) return
    setStarting(true)
    setSelectedCards(EMPTY_CARDS)
    clearRejection()
    const started = await startPuzzle()
    setStarting(false)
    if (started === 'already_played') {
      showToast('You’ve already solved today’s puzzle', 'error')
      refreshStatus()
      return
    }
    if (!started) {
      showToast('Couldn’t load today’s puzzle. Check your connection.', 'error')
      return
    }

    const resumed = started.found.length > 0 || status?.me.attempted === true
    const local = runRef.current
    const sameRun = local?.gameId === started.game_id
    putRun({
      date: started.date,
      number: started.number,
      gameId: started.game_id,
      cards: started.cards,
      status: 'playing',
      // A resumed run keeps the clock it started with.
      startedAtMs: sameRun ? local!.startedAtMs : resumed ? Math.min(Date.parse(started.started_at), Date.now()) : Date.now(),
      elapsedMs: 0,
      found: sameRun && local!.found.length >= started.found.length ? local!.found : started.found,
      misses: sameRun ? local!.misses : 0,
      attempts: sameRun ? local!.attempts : undefined,
      rivalMs: sameRun ? local!.rivalMs : shared?.number === started.number ? shared.elapsed_ms : undefined
    })
    if (!resumed) setClockPending(true)
    track('game_start', { mode: MODE, ranked: true, resumed })
  }

  const claim = (cards: number[], thirdCardMissing = false, atMs = Date.now()) => {
    const current = runRef.current
    if (!current || current.status !== 'playing') return
    const sorted = [...cards].sort((a, b) => a - b)
    setSelectedCards(EMPTY_CARDS)

    if (thirdCardMissing || !isSet(sorted[0]!, sorted[1]!, sorted[2]!)) {
      putRun({ ...current, misses: current.misses + 1, attempts: `${current.attempts ?? ''}m` })
      showToast(thirdCardMissing ? THIRD_CARD_MISSING : missMessage('Not a set'), 'error')
      flashRejection(cards)
      return
    }
    if (current.found.some(found => sameSet(found.cards, sorted))) {
      showToast('Already found', 'error')
      flashRejection(cards)
      return
    }

    const tMs = atMs - current.startedAtMs
    const found = [...current.found, { cards: sorted, t_ms: tMs }]
    const finished = found.length === SET_COUNT
    const next: PuzzleRun = {
      ...current,
      found,
      attempts: `${current.attempts ?? ''}h`,
      elapsedMs: tMs,
      status: finished ? 'finished' : 'playing',
      submission: finished ? 'pending' : current.submission
    }
    putRun(next)
    bumpClaims()
    playSet()

    if (found.length === 1) track('first_set', { mode: MODE, seconds: seconds(tMs) })
    if (!finished) {
      reportPuzzleProgress(next.gameId, found)
      showToast(`${found.length} of ${SET_COUNT}`, 'success')
      return
    }
    track('game_complete', { mode: MODE, seconds: seconds(tMs), misses: next.misses, sets: SET_COUNT, ranked: true })
    void submit(next)
  }

  // The reveal's timer claims with whatever state is current by then.
  const claimRef = useRef(claim)
  claimRef.current = claim

  const handleCardClick = (cardId: number) => {
    if (!run || run.status !== 'playing' || clockPending || starting || autoReveal.revealing) return
    const picked = selectedCards.includes(cardId)
      ? selectedCards.filter(id => id !== cardId)
      : selectedCards.length < 3 ? [...selectedCards, cardId] : selectedCards
    const pick = autoCompletePick(picked, run.cards, twoCardModeOn(getSavedName()))
    if (pick.cards.length > selectedCards.length && pick.cards.length < 3 && !pick.missing) playSelection()
    setSelectedCards(pick.cards.length ? pick.cards : EMPTY_CARDS)
    if (pick.filled !== null) {
      const sorted = [...pick.cards].sort((a, b) => a - b)
      if (run.found.some(found => sameSet(found.cards, sorted))) {
        // Same outcome as a 3-card repeat in claim(): a toast, no miss.
        clearRejection()
        setSelectedCards(EMPTY_CARDS)
        showToast('Already found', 'error')
        autoReveal.reveal(pick.cards, pick.filled, undefined, false, 'repeat')
        return
      }
      const atMs = Date.now()
      autoReveal.reveal(pick.cards, pick.filled, () => claimRef.current(pick.cards, false, atMs))
    } else if (pick.cards.length === 3 || pick.missing) claim(pick.cards, pick.missing)
  }

  const handleCardClickRef = useRef(handleCardClick)
  handleCardClickRef.current = handleCardClick
  const onCardClick = useCallback((cardId: number) => handleCardClickRef.current(cardId), [])

  const toastNode = toast && <Toast message={toast} onClose={dismissToast} />
  const playing = starting || run?.status === 'playing'
  // An unfinished run (wiped browser, other device) resumes instead of showing a card.
  const showCard = !playing && Boolean(result)
  useGameMenu(showCard ? [] : [{ label: 'Leaderboard', onSelect: panel.toggle }])
  const dailyDone = useOtherDailyDone('daily', showCard)

  if (showCard && result) {
    return (
      <>
        {toastNode}
        <DailyCard
          number={result.number}
          kind="puzzle"
          title={`Puzzle #${result.number}`}
          result={result}
          streak={streak}
          note={finishedRun && !submitting && <SubmissionNote submission={finishedRun.submission} onRetry={() => void submit(finishedRun)} />}
          submitting={submitting}
          status={status}
          statusError={statusError}
          onRetryStatus={refreshStatus}
          playerId={playerId}
          onShare={() => void share(result)}
          shareNote={shareNote}
          onNextDeal={goToToday}
          stale={staleRun}
          onNameScore={onNameScore}
          next={dailyDone ? PRACTICE_LINK : { href: '/daily', label: 'Daily Deal' }}
          noun="puzzle"
          marksLabel="Your attempts"
          emptyText="No times yet — find all 6 sets to take the top spot."
          rivalMs={finishedRun && !staleRun ? finishedRun.rivalMs : undefined}
        />
      </>
    )
  }

  let overlay: { label: string; content: React.ReactNode } | null = null
  if (!playing && status) {
    const resuming = status.me.attempted
    overlay = {
      label: `Puzzle #${status.number}`,
      content: (
        <StartCard
          challenge={shared && !resuming && <Challenge shared={shared} number={status.number} name="Puzzle" />}
          lines={resuming ? ['Pick up where you left off.', 'Your clock kept running.'] : START_LINES}
          action={resuming ? 'Continue' : 'Start'}
          onStart={() => void begin()}
          starting={starting}
          streak={streak}
          offerRules={newPlayer && !resuming}
        />
      )
    }
  } else if (!playing) {
    overlay = {
      label: 'Puzzle',
      content: statusError ? (
        <>
          <p role="status" className="mt-2 text-sm text-neutral-700 dark:text-neutral-200">Couldn’t load today’s puzzle.</p>
          <button type="button" onClick={refreshStatus} className={`${primaryButton} mt-4 w-full`}>Try again</button>
        </>
      ) : (
        <StartCard lines={START_LINES} onStart={() => void begin()} starting={starting} streak={0} offerRules={newPlayer} loading />
      )
    }
  }

  const foundCount = run && !starting ? run.found.length : 0

  return (
    <>
      {toastNode}
      <GameLayout
        cover={overlay && <StartStage label={overlay.label}>{overlay.content}</StartStage>}
        hud={
          // Before a run the strip is only its room: the start card names the puzzle, and there's no clock yet.
          <Hud>
            {playing && (
              <>
                <SoloTimer
                  startedAtMs={run?.startedAtMs ?? 0}
                  elapsedMs={run?.status === 'finished' ? run.elapsedMs : 0}
                  running={isPlaying}
                  loading={!run || starting}
                />
                {!starting && number !== undefined && <HudChip>Puzzle #{number}</HudChip>}
                {run && !starting && (
                  <>
                    <HudDivider />
                    <HudStat
                      value={<><ScoreValue value={foundCount} animationKey={claimAnimationKey} />/{SET_COUNT}</>}
                      label="sets found"
                      shortLabel="sets"
                    />
                  </>
                )}
              </>
            )}
          </Hud>
        }
        board={
          <>
            <Board
              cards={run && !starting && playing ? run.cards : EMPTY_CARDS}
              selectedCards={selectedCards}
              rejectedCards={rejectedCards}
              completedCards={autoReveal.cards}
              autoFilledCard={autoReveal.filled}
              completedTone={autoReveal.tone}
              onCardClick={onCardClick}
              claiming={clockPending}
              loading={starting}
              gameOver={overlay !== null}
              resumes
            />
            <FoundSets found={run && playing && !starting ? run.found : []} total={SET_COUNT} latestKey={claimAnimationKey} />
          </>
        }
        panel={
          <SidePanel open={panel.open} onClose={() => panel.setOpen(false)} title="Leaderboard" isDesktop={panel.isDesktop}>
            <DailyPanel
              status={status}
              error={statusError}
              onRetry={refreshStatus}
              playerId={playerId}
              noun="puzzle"
              label={status ? `Puzzle #${status.number}` : undefined}
              emptyText="No times yet — find all 6 sets to take the top spot."
            />
          </SidePanel>
        }
      />
    </>
  )
}

export default PuzzleGame
