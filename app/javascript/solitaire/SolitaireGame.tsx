import React, { useCallback, useState, useEffect, useRef } from 'react'
import { primaryButton, quietButton, secondaryButton, secondaryButtonSmall } from '../lib/buttons'
import Board from '../components/Board'
import GameLayout from '../components/GameLayout'
import ResultDialog from '../components/ResultDialog'
import { openFeedbackDialog } from '../components/FeedbackDialog'
import SidePanel from '../components/SidePanel'
import Toast from '../components/Toast'
import SolitaireHud from './SolitaireHud'
import SolitairePanel, { SoloLeaderboard, type LeaderboardPeriod } from './SolitairePanel'
import { formatTime } from './time'
import PersonalBestCelebration, { type PersonalBestScope } from '../components/PersonalBestCelebration'
import { signedInEmail } from '../lib/player_id'
import { useSound } from '../components/SoundProvider'
import { useSoloScores } from '../hooks/useSoloScores'
import { useSidePanel } from '../hooks/useSidePanel'
import { useAutoCompleteReveal } from '../hooks/useAutoCompleteReveal'
import { useFeedback } from '../hooks/useFeedback'
import {
  applySoloClaim,
  isRoundOver,
  restoreSoloDeal,
  startSoloDeal,
  type SoloDealState
} from '../lib/solo_deal'
import {
  getPlayerDisplayName,
  reportSoloProgress,
  PROGRESS_SYNC_EVERY,
  startSoloGame,
  submitSoloScore,
  type ClaimEvent,
  type LeaderboardEntry
} from '../lib/solo_api'
import { seconds, track, type GameModeEvent } from '../lib/analytics'
import { afterNextPaint } from '../lib/after_paint'
import { missMessage } from '../rules/Tour'
import { autoCompletePick, twoCardModeOn, THIRD_CARD_MISSING } from '../lib/two_card_mode'

const MODE: GameModeEvent = 'solo'
const LOCAL_STORAGE_KEY = 'setgame_solo_state_v2'
// Session-scoped so a reload mid-game doesn't report the same quit twice.
const QUIT_REPORTED_KEY = 'setgame_quit_reported'
const BEST_TIMES_KEY = 'setgame_solo_best_times'
// Discard an in-progress solo game once the player has been away this long.
const IDLE_RESET_MS = 15 * 60 * 1000
// The results dialog shows the top of the leaderboard; the side panel has the rest.
const RESULTS_LEADERBOARD_SIZE = 5
const EMPTY_CARDS: number[] = []


interface RecentClaim {
  cards: number[]
}

export type SoloStatus = 'playing' | 'paused' | 'round_over'

type QuitReason = 'new_game' | 'idle' | 'page_hide'

type SavedSoloState = {
  board: number[]
  deck: number[]
  status: SoloStatus
  recentClaims: RecentClaim[]
  startedAtMs: number
  elapsedMs: number
  gameId: string | null
  seed: number
  rngState: number
  events: ClaimEvent[]
  eligible: boolean
  // Invalid claims so far; informational only, the server never sees them.
  misses: number
  submissionStatus?: 'pending' | 'submitted' | 'rejected'
  // Wall-clock time of the last save (i.e. last meaningful activity).
  savedAtMs: number
}

function loadSavedGame(): SavedSoloState | null {
  try {
    const stored = localStorage.getItem(LOCAL_STORAGE_KEY)
    if (!stored) return null
    const parsed = JSON.parse(stored) as SavedSoloState
    if (
      !Array.isArray(parsed.board) ||
      !Array.isArray(parsed.deck) ||
      ![...parsed.board, ...parsed.deck].every(id => Number.isInteger(id) && id >= 1 && id <= 81) ||
      new Set([...parsed.board, ...parsed.deck]).size !== parsed.board.length + parsed.deck.length ||
      (parsed.status !== 'playing' && parsed.status !== 'paused' && parsed.status !== 'round_over') ||
      !Array.isArray(parsed.recentClaims) ||
      !parsed.recentClaims.every(claim => claim && Array.isArray(claim.cards) && claim.cards.length === 3 && claim.cards.every(id => Number.isInteger(id) && id >= 1 && id <= 81)) ||
      !Number.isFinite(parsed.startedAtMs) ||
      !Number.isFinite(parsed.elapsedMs) || parsed.elapsedMs < 0 ||
      !Number.isFinite(parsed.seed)
    ) {
      return null
    }
    return {
      ...parsed,
      events: Array.isArray(parsed.events) ? parsed.events : [],
      eligible: Boolean(parsed.eligible && parsed.gameId),
      misses: Number.isInteger(parsed.misses) && parsed.misses > 0 ? parsed.misses : 0,
      rngState: typeof parsed.rngState === 'number' ? parsed.rngState : 0,
      gameId: parsed.gameId || null,
      // Older saves have no savedAtMs; approximate last activity from the
      // timer values that were current when the save was written.
      savedAtMs:
        typeof parsed.savedAtMs === 'number'
          ? parsed.savedAtMs
          : parsed.startedAtMs + Math.max(0, parsed.elapsedMs)
    }
  } catch {
    return null
  }
}

/** Adds a finished time to this browser's list and returns the best one before it, if any. */
function recordDeviceTime(finalMs: number): number | null {
  try {
    const stored: unknown = JSON.parse(localStorage.getItem(BEST_TIMES_KEY) || '[]')
    const times = (Array.isArray(stored) ? stored : []).filter((time): time is { ms: number; at: string } => (
      time !== null && typeof time === 'object' && Number.isFinite(time.ms) && time.ms > 0 &&
      typeof time.at === 'string' && Number.isFinite(Date.parse(time.at))
    ))
    const previousBest = times.length ? Math.min(...times.map(time => time.ms)) : null
    times.push({ ms: finalMs, at: new Date().toISOString() })
    times.sort((a, b) => a.ms - b.ms)
    localStorage.setItem(BEST_TIMES_KEY, JSON.stringify(times.slice(0, 10)))
    return previousBest
  } catch {
    // Local records are optional when browser storage is unavailable.
    return null
  }
}

function saveGame(state: Omit<SavedSoloState, 'savedAtMs'>): void {
  try {
    localStorage.setItem(
      LOCAL_STORAGE_KEY,
      JSON.stringify({ ...state, savedAtMs: Date.now() })
    )
  } catch {
    // Ignore storage failures
  }
}

const SolitaireGame: React.FC = () => {
  const { playSelection, playSet } = useSound()
  const [bestImprovement, setBestImprovement] = useState<{ finalMs: number; ms: number; scope: PersonalBestScope } | null>(null)
  const deviceBestRef = useRef<number | null>(null)
  const [claimAnimationKey, setClaimAnimationKey] = useState(0)
  const [board, setBoard] = useState<number[]>(EMPTY_CARDS)
  const [deck, setDeck] = useState<number[]>(EMPTY_CARDS)
  const [status, setStatus] = useState<SoloStatus>('playing')
  const [selectedCards, setSelectedCards] = useState<number[]>(EMPTY_CARDS)
  const autoReveal = useAutoCompleteReveal()
  const { toast, rejectedCards, showToast, dismissToast, flashRejection, clearRejection } = useFeedback()
  const [elapsedMs, setElapsedMs] = useState(0)
  const [recentClaims, setRecentClaims] = useState<RecentClaim[]>([])
  const [startedAtMs, setStartedAtMs] = useState(Date.now())
  const [period, setPeriod] = useState<LeaderboardPeriod>('daily')
  const [submitting, setSubmitting] = useState(false)
  const [submissionError, setSubmissionError] = useState<string | null>(null)
  const submissionStatusRef = useRef<SavedSoloState['submissionStatus']>(undefined)
  const [isStarting, setIsStarting] = useState(true)
  // A fresh deal's clock waits until its cards are on screen.
  const [clockPending, setClockPending] = useState(false)
  const [resultsOpen, setResultsOpen] = useState(false)
  // This game's accepted score, so the results can point it out on the leaderboard.
  const [submittedScore, setSubmittedScore] = useState<LeaderboardEntry | null>(null)
  const panel = useSidePanel()
  const scores = useSoloScores(period, panel.open || resultsOpen)
  const startRequestRef = useRef<AbortController | null>(null)
  const gameGenerationRef = useRef(0)
  const dealStateRef = useRef<SoloDealState | null>(null)
  const eventsRef = useRef<ClaimEvent[]>([])
  const eligibleRef = useRef(false)
  const gameIdRef = useRef<string | null>(null)
  const seedRef = useRef(0)
  const submittedRef = useRef(false)
  const recentClaimsRef = useRef<RecentClaim[]>([])
  const missesRef = useRef(0)
  const progressSentRef = useRef<{ gameId: string; sets: number } | null>(null)
  // Wall-clock time of the last meaningful activity (save or card interaction),
  // and the last activity timestamp already written to localStorage.
  const lastActivityAtRef = useRef(Date.now())
  const lastSavedActivityAtRef = useRef(lastActivityAtRef.current)

  useEffect(() => {
    recentClaimsRef.current = recentClaims
  }, [recentClaims])

  const writeSave = (
    deal: SoloDealState,
    opts: {
      status: SoloStatus
      recentClaims: RecentClaim[]
      startedAtMs: number
      elapsedMs: number
      gameId: string | null
      seed: number
      events: ClaimEvent[]
      eligible: boolean
    }
  ) => {
    saveGame({
      board: deal.board,
      deck: deal.deck,
      status: opts.status,
      recentClaims: opts.recentClaims,
      startedAtMs: opts.startedAtMs,
      elapsedMs: opts.elapsedMs,
      gameId: opts.gameId,
      seed: opts.seed,
      rngState: deal.rng.getState(),
      events: opts.events,
      eligible: opts.eligible,
      misses: missesRef.current,
      submissionStatus: submissionStatusRef.current
    })
    const savedAt = Date.now()
    lastActivityAtRef.current = savedAt
    lastSavedActivityAtRef.current = savedAt
  }

  const syncProgress = () => {
    const gameId = gameIdRef.current
    const sets = eventsRef.current.length
    if (!gameId || sets === 0) return
    const sent = progressSentRef.current
    if (sent?.gameId === gameId && sent.sets >= sets) return
    progressSentRef.current = { gameId, sets }
    reportSoloProgress(gameId, eventsRef.current)
  }

  /** Reports the current game as abandoned if it is still being played. */
  const reportQuit = (reason: QuitReason) => {
    if (isStarting || !dealStateRef.current || (status !== 'playing' && status !== 'paused')) return
    const key = gameIdRef.current ?? `local:${seedRef.current}`
    let reported = false
    try {
      reported = sessionStorage.getItem(QUIT_REPORTED_KEY) === key
      sessionStorage.setItem(QUIT_REPORTED_KEY, key)
    } catch {
      // Without session storage a reload may report the same quit twice.
    }
    if (!reported) {
      track('game_quit', {
        mode: MODE,
        reason,
        sets: eventsRef.current.length,
        seconds: seconds(status === 'playing' ? Date.now() - startedAtMs : elapsedMs)
      })
    }
    syncProgress()
  }

  const applyDeal = (
    deal: SoloDealState,
    opts: {
      gameId: string | null
      seed: number
      eligible: boolean
      status?: SoloStatus
      elapsedMs?: number
      startedAtMs?: number
      recentClaims?: RecentClaim[]
      events?: ClaimEvent[]
      misses?: number
      savedAtMs?: number
    }
  ) => {
    dealStateRef.current = deal
    missesRef.current = opts.misses ?? 0
    setBoard([...deal.board])
    setDeck([...deal.deck])

    eligibleRef.current = opts.eligible
    gameIdRef.current = opts.gameId ?? null
    seedRef.current = opts.seed

    const ev = opts.events || []
    eventsRef.current = ev

    const claims = opts.recentClaims || []
    setRecentClaims(claims)
    recentClaimsRef.current = claims

    const started = opts.startedAtMs ?? Date.now()
    setStartedAtMs(started)
    setElapsedMs(opts.elapsedMs ?? 0)

    const st = opts.status || 'playing'
    setStatus(st)
    setIsStarting(false)
    setClockPending(opts.startedAtMs === undefined && st === 'playing')
    setSelectedCards(EMPTY_CARDS)
    clearRejection()
    submittedRef.current = st === 'round_over'

    if (opts.savedAtMs !== undefined) {
      lastActivityAtRef.current = opts.savedAtMs
      lastSavedActivityAtRef.current = opts.savedAtMs
      return
    }

    writeSave(deal, {
      status: st,
      recentClaims: claims,
      startedAtMs: started,
      elapsedMs: opts.elapsedMs ?? 0,
      gameId: opts.gameId ?? null,
      seed: opts.seed,
      events: ev,
      eligible: opts.eligible
    })
  }

  const startNewGame = async (quitReason: QuitReason = 'new_game') => {
    autoReveal.cancel()
    reportQuit(quitReason)
    startRequestRef.current?.abort()
    const request = new AbortController()
    startRequestRef.current = request
    gameGenerationRef.current += 1
    setIsStarting(true)
    setResultsOpen(false)
    setSubmitting(false)
    setSubmissionError(null)
    setSubmittedScore(null)
    setBestImprovement(null)
    deviceBestRef.current = null
    submissionStatusRef.current = undefined
    setSelectedCards(EMPTY_CARDS)
    clearRejection()

    const remote = await startSoloGame(request.signal)
    if (request.signal.aborted) return
    startRequestRef.current = null
    submittedRef.current = false
    if (remote) {
      const deal = startSoloDeal(remote.seed)
      applyDeal(deal, {
        gameId: remote.game_id,
        seed: remote.seed,
        eligible: true,
        status: 'playing',
        events: []
      })
      track('game_start', { mode: MODE, ranked: true })
      return
    }

    const localSeed = crypto.getRandomValues(new Uint32Array(1))[0]!
    const deal = startSoloDeal(localSeed)
    applyDeal(deal, {
      gameId: null,
      seed: localSeed,
      eligible: false,
      status: 'playing',
      events: []
    })
    track('game_start', { mode: MODE, ranked: false })
    showToast("Offline — won't count for leaderboard", 'error')
  }

  const startFreshAfterIdle = () => {
    // Stamp activity first so overlapping timer ticks don't re-trigger the reset.
    lastActivityAtRef.current = Date.now()
    showToast('New game — previous game was idle for 15+ minutes', 'success')
    void startNewGame('idle')
  }

  const celebrate = (finalMs: number, previousBestMs: number | null, scope: PersonalBestScope) => {
    if (previousBestMs !== null && finalMs < previousBestMs) setBestImprovement({ finalMs, ms: previousBestMs - finalMs, scope })
  }

  const finishGame = async (finalMs: number, claimEvents: ClaimEvent[]) => {
    if (submittedRef.current) return
    submittedRef.current = true

    deviceBestRef.current = recordDeviceTime(finalMs)

    if (!eligibleRef.current || !gameIdRef.current) {
      // An unranked run never reaches the account, so only an anonymous player hears about it.
      if (!signedInEmail()) celebrate(finalMs, deviceBestRef.current, 'device')
      if (!eligibleRef.current) {
        showToast('Not ranked — this game was paused or offline', 'error')
        syncProgress()
      }
      return
    }

    await submitFinishedGame(finalMs, claimEvents)
  }

  const submitFinishedGame = async (finalMs: number, claimEvents: ClaimEvent[]) => {
    if (submitting || !eligibleRef.current || !gameIdRef.current) return
    setSubmitting(true)
    setSubmissionError(null)
    const generation = gameGenerationRef.current
    const res = await submitSoloScore({
      game_id: gameIdRef.current,
      elapsed_ms: finalMs,
      events: claimEvents,
      display_name: getPlayerDisplayName()
    })
    if (generation !== gameGenerationRef.current) return
    setSubmitting(false)

    submissionStatusRef.current = res.ok ? 'submitted' : res.retryable ? 'pending' : 'rejected'
    const saved = loadSavedGame()
    if (saved?.gameId === gameIdRef.current && saved?.status === 'round_over') {
      saveGame({ ...saved, submissionStatus: submissionStatusRef.current })
    }

    if (res.ok) {
      // The leaderboard's "Your best" is the server's record for this player
      // (the account when signed in), so the banner compares against the same.
      if (res.previousBestMs !== undefined) {
        const deviceBest = signedInEmail() ? null : deviceBestRef.current
        if (res.previousBestMs === null) celebrate(finalMs, deviceBest, 'device')
        else celebrate(finalMs, deviceBest === null ? res.previousBestMs : Math.min(res.previousBestMs, deviceBest), 'all_time')
      }
      setSubmittedScore(res.score ?? null)
      showToast(`Submitted! ${formatTime(finalMs)}`, 'success')
      scores.refresh()
    } else if (res.retryable) {
      setSubmissionError('Your time is saved. Retry when you’re connected.')
    } else {
      showToast('This run couldn’t be verified', 'error')
      syncProgress()
    }
  }

  const claimSet = (cardIds: number[], thirdCardMissing = false, atMs = Date.now()) => {
    const deal = dealStateRef.current
    if (!deal || status !== 'playing') return

    // Apply the claim in sorted order — the submitted event is sorted and the
    // server replays it in that order. Card positions after a replace-in-place
    // depend on iteration order, and board order feeds the (order-sensitive)
    // full-board reshuffle, so applying in selection order could desync the
    // replay and get a legitimate run rejected.
    const sortedCards = [...cardIds].sort((a, b) => a - b)
    const result = thirdCardMissing ? { ok: false as const, error: THIRD_CARD_MISSING } : applySoloClaim(deal, sortedCards)
    if (!result.ok) {
      missesRef.current += 1
      writeSave(deal, {
        status: 'playing',
        recentClaims,
        startedAtMs,
        elapsedMs: Date.now() - startedAtMs,
        gameId: gameIdRef.current,
        seed: seedRef.current,
        events: eventsRef.current,
        eligible: eligibleRef.current
      })
      showToast(missMessage(result.error), 'error')
      flashRejection(cardIds)
      setSelectedCards(EMPTY_CARDS)
      return
    }

    const tMs = atMs - startedAtMs
    const event: ClaimEvent = {
      type: 'claim',
      cards: sortedCards,
      t_ms: tMs
    }
    const newEvents = [...eventsRef.current, event]
    eventsRef.current = newEvents

    setBoard([...deal.board])
    setDeck([...deal.deck])
    setSelectedCards(EMPTY_CARDS)
    setClaimAnimationKey(value => value + 1)
    playSet()
    showToast('Set found!', 'success')

    const updatedRecentClaims = [{ cards: cardIds }, ...recentClaims].slice(0, 8)
    setRecentClaims(updatedRecentClaims)
    recentClaimsRef.current = updatedRecentClaims

    if (newEvents.length % PROGRESS_SYNC_EVERY === 0 && !isRoundOver(deal)) syncProgress()

    if (newEvents.length === 1) track('first_set', { mode: MODE, seconds: seconds(tMs) })
    if (newEvents.length === 10) track('set_10', { mode: MODE, seconds: seconds(tMs) })

    if (isRoundOver(deal)) {
      track('game_complete', {
        mode: MODE,
        seconds: seconds(tMs),
        misses: missesRef.current,
        sets: newEvents.length,
        ranked: eligibleRef.current
      })
      submissionStatusRef.current = eligibleRef.current ? 'pending' : undefined
      setStatus('round_over')
      setElapsedMs(tMs)
      setResultsOpen(true)
      writeSave(deal, {
        status: 'round_over',
        recentClaims: updatedRecentClaims,
        startedAtMs,
        elapsedMs: tMs,
        gameId: gameIdRef.current,
        seed: seedRef.current,
        events: newEvents,
        eligible: eligibleRef.current
      })
      void finishGame(tMs, newEvents)
      return
    }

    writeSave(deal, {
      status: 'playing',
      recentClaims: updatedRecentClaims,
      startedAtMs,
      elapsedMs: tMs,
      gameId: gameIdRef.current,
      seed: seedRef.current,
      events: newEvents,
      eligible: eligibleRef.current
    })
  }

  // The reveal's timer claims with whatever state is current by then.
  const claimSetRef = useRef(claimSet)
  claimSetRef.current = claimSet

  const handleCardClick = (cardId: number) => {
    if (isStarting || clockPending || status !== 'playing' || autoReveal.revealing) return
    if (Date.now() - lastActivityAtRef.current >= IDLE_RESET_MS) {
      startFreshAfterIdle()
      return
    }
    lastActivityAtRef.current = Date.now()

    const picked = selectedCards.includes(cardId)
      ? selectedCards.filter(id => id !== cardId)
      : selectedCards.length < 3
        ? [...selectedCards, cardId]
        : selectedCards
    const pick = autoCompletePick(picked, board, twoCardModeOn(getPlayerDisplayName()))

    if (pick.cards.length > selectedCards.length && pick.cards.length < 3 && !pick.missing) playSelection()
    setSelectedCards(pick.cards.length ? pick.cards : EMPTY_CARDS)
    if (pick.filled !== null) {
      const atMs = Date.now()
      autoReveal.reveal(pick.cards, pick.filled, () => claimSetRef.current(pick.cards, false, atMs), true)
    } else if (pick.cards.length === 3 || pick.missing) {
      claimSet(pick.cards, pick.missing)
    }
  }

  const handleCardClickRef = useRef(handleCardClick)
  handleCardClickRef.current = handleCardClick
  const onCardClick = useCallback((cardId: number) => handleCardClickRef.current(cardId), [])

  const togglePause = () => {
    if (isStarting) return
    autoReveal.cancel()
    if (status === 'playing') {
      const nowElapsed = Date.now() - startedAtMs
      setElapsedMs(nowElapsed)
      setStatus('paused')
      setSelectedCards(EMPTY_CARDS)
      // The paused card says so; no toast on top of it.
      eligibleRef.current = false
      if (dealStateRef.current) {
        writeSave(dealStateRef.current, {
          status: 'paused',
          recentClaims,
          startedAtMs,
          elapsedMs: nowElapsed,
          gameId: gameIdRef.current,
          seed: seedRef.current,
          events: eventsRef.current,
          eligible: false
        })
      }
    } else if (status === 'paused') {
      if (Date.now() - lastActivityAtRef.current >= IDLE_RESET_MS) {
        startFreshAfterIdle()
        return
      }
      const newStart = Date.now() - elapsedMs
      setStartedAtMs(newStart)
      setStatus('playing')
      if (dealStateRef.current) {
        writeSave(dealStateRef.current, {
          status: 'playing',
          recentClaims,
          startedAtMs: newStart,
          elapsedMs,
          gameId: gameIdRef.current,
          seed: seedRef.current,
          events: eventsRef.current,
          eligible: false
        })
      }
    }
  }

  const togglePauseRef = useRef(togglePause)
  togglePauseRef.current = togglePause
  const onResume = useCallback(() => togglePauseRef.current(), [])

  useEffect(() => {
    if (!clockPending) return
    return afterNextPaint(() => {
      const now = Date.now()
      setStartedAtMs(now)
      setClockPending(false)
      if (dealStateRef.current && eventsRef.current.length === 0) {
        writeSave(dealStateRef.current, {
          status: 'playing',
          recentClaims: recentClaimsRef.current,
          startedAtMs: now,
          elapsedMs: 0,
          gameId: gameIdRef.current,
          seed: seedRef.current,
          events: eventsRef.current,
          eligible: eligibleRef.current
        })
      }
    })
  }, [clockPending])

  useEffect(() => {
    if (isStarting || clockPending || status !== 'playing') return

    const persistActivity = () => {
      if (!dealStateRef.current || startRequestRef.current) return
      if (lastActivityAtRef.current <= lastSavedActivityAtRef.current) return
      const now = Date.now()
      if (now - lastActivityAtRef.current >= IDLE_RESET_MS) return
      writeSave(dealStateRef.current, {
        status: 'playing',
        recentClaims: recentClaimsRef.current,
        startedAtMs,
        elapsedMs: now - startedAtMs,
        gameId: gameIdRef.current,
        seed: seedRef.current,
        events: eventsRef.current,
        eligible: eligibleRef.current
      })
    }

    const onVisibilityChange = () => {
      if (document.visibilityState === 'visible') {
        if (!startRequestRef.current && Date.now() - lastActivityAtRef.current >= IDLE_RESET_MS) {
          startFreshAfterIdle()
        }
      } else {
        persistActivity()
      }
    }

    const onPageHide = () => {
      persistActivity()
    }

    document.addEventListener('visibilitychange', onVisibilityChange)
    window.addEventListener('pagehide', onPageHide)
    return () => {
      document.removeEventListener('visibilitychange', onVisibilityChange)
      window.removeEventListener('pagehide', onPageHide)
    }
  }, [isStarting, clockPending, status, startedAtMs])

  useEffect(() => {
    if (isStarting || (status !== 'playing' && status !== 'paused')) return
    // Closing or navigating away mid-game is the clearest abandon signal; any
    // hide (tab switch, phone lock) may be the last chance to record progress.
    const onPageHide = () => reportQuit('page_hide')
    const onVisibilityChange = () => {
      if (document.visibilityState === 'hidden') syncProgress()
    }
    window.addEventListener('pagehide', onPageHide)
    document.addEventListener('visibilitychange', onVisibilityChange)
    return () => {
      window.removeEventListener('pagehide', onPageHide)
      document.removeEventListener('visibilitychange', onVisibilityChange)
    }
  }, [isStarting, status, startedAtMs, elapsedMs])

  useEffect(() => {
    const saved = loadSavedGame()
    const staleInProgress =
      saved !== null &&
      saved.status !== 'round_over' &&
      Date.now() - saved.savedAtMs >= IDLE_RESET_MS
    if (staleInProgress) {
      // The player was away 15+ minutes: discard the stale game, deal fresh.
      track('game_quit', { mode: MODE, reason: 'idle', sets: saved.events.length })
      if (saved.gameId && saved.events.length > 0) reportSoloProgress(saved.gameId, saved.events)
      startFreshAfterIdle()
    } else if (saved && (saved.board.length > 0 || saved.status === 'round_over')) {
      const deal = restoreSoloDeal(saved.board, saved.deck, saved.rngState)
      const wasPaused = saved.status === 'paused'
      submissionStatusRef.current = saved.submissionStatus
      const pendingSubmission = saved.status === 'round_over' && saved.submissionStatus === 'pending'
      if (pendingSubmission) setSubmissionError('Your time is saved. Retry when you’re connected.')
      applyDeal(deal, {
        gameId: saved.gameId,
        seed: saved.seed,
        eligible: saved.eligible && !wasPaused && (saved.status !== 'round_over' || pendingSubmission),
        status: saved.status,
        elapsedMs:
          saved.status === 'playing' ? Date.now() - saved.startedAtMs : saved.elapsedMs,
        startedAtMs:
          saved.status === 'playing' ? saved.startedAtMs : Date.now() - saved.elapsedMs,
        recentClaims: saved.recentClaims,
        events: saved.events,
        misses: saved.misses,
        savedAtMs: saved.savedAtMs
      })
    } else {
      void startNewGame()
    }
    return () => {
      startRequestRef.current?.abort()
      gameGenerationRef.current += 1
    }
  }, [])

  const isFinished = !isStarting && status === 'round_over'
  const showResults = resultsOpen && isFinished
  const toastNode = toast && <Toast message={toast} onClose={dismissToast} />

  const resultTime = (
    <>
      <div className="mt-1 text-3xl font-semibold tabular-nums tracking-tight text-neutral-900 dark:text-neutral-100">
        {formatTime(elapsedMs)}
      </div>
      <div className="mt-0.5 text-sm text-neutral-500 dark:text-neutral-400">Cleared the deck</div>
    </>
  )

  const submissionNote = (
    <>
      {submitting && (
        <p role="status" className="mt-2 text-xs text-neutral-500 dark:text-neutral-400">Submitting…</p>
      )}
      {submissionError && !submitting && (
        <div className="mt-3 rounded-xl bg-amber-50 p-2.5 text-xs text-amber-900 dark:bg-amber-950/40 dark:text-amber-200">
          <p role="status">{submissionError}</p>
          <button
            type="button"
            onClick={() => void submitFinishedGame(elapsedMs, eventsRef.current)}
            className={`${secondaryButtonSmall} mt-2`}
          >
            Retry submission
          </button>
        </div>
      )}
    </>
  )

  // A device best waits for the server's record, so it never claims a time
  // the leaderboard's "Your best" beats (unless that record can't be loaded).
  const allTimeBest = scores.allTimeBest
  const showBest = bestImprovement !== null && (
    bestImprovement.scope === 'all_time' ||
    (allTimeBest === undefined ? scores.personalBestError !== null : allTimeBest === null || bestImprovement.finalMs <= allTimeBest.elapsed_ms)
  )

  // What stays on the board once the results are closed.
  const finishCard = (
    <>
      {resultTime}
      {submissionNote}
      <div className="mt-4 flex gap-2">
        <button type="button" onClick={() => void startNewGame()} className={`${primaryButton} flex-1`}>
          Play again
        </button>
        <button type="button" onClick={() => setResultsOpen(true)} className={secondaryButton}>
          Results
        </button>
      </div>
    </>
  )

  return (
    <>
      {!showResults && toastNode}

      <ResultDialog
        open={showResults}
        onClose={() => setResultsOpen(false)}
        label="Round over"
        toast={toastNode}
        actions={
          <button type="button" onClick={() => void startNewGame()} className={`${primaryButton} w-full`}>
            Play again
          </button>
        }
      >
        {resultTime}
        {showBest && bestImprovement !== null && <PersonalBestCelebration improvementMs={bestImprovement.ms} scope={bestImprovement.scope} />}
        {submissionNote}
        <div className="mt-5 border-t border-neutral-100 pt-4 text-left dark:border-neutral-700">
          <SoloLeaderboard
            leaderboard={scores.leaderboard}
            personalBest={scores.personalBest}
            scoresLoading={scores.loading}
            scoresError={scores.error}
            personalBestError={scores.personalBestError}
            onRetryScores={scores.refresh}
            period={period}
            leaderboardPeriod={scores.leaderboardPeriod}
            scoresStale={scores.stale}
            onPeriodChange={setPeriod}
            limit={RESULTS_LEADERBOARD_SIZE}
            highlight={entry => (
              submittedScore !== null &&
              entry.player_id === submittedScore.player_id &&
              entry.completed_at === submittedScore.completed_at
            )}
          />
          <div className="-mb-1 mt-2 flex justify-center">
            <button
              type="button"
              data-feedback-trigger
              onClick={() => openFeedbackDialog({ source: 'result', mode: 'solo' })}
              className={quietButton}
            >
              Feedback
            </button>
          </div>
        </div>
      </ResultDialog>

      <GameLayout
        hud={
          <SolitaireHud
            elapsedMs={elapsedMs}
            startedAtMs={startedAtMs}
            isStarting={isStarting}
            deckCount={deck.length}
            setsFound={eventsRef.current.length}
            claimAnimationKey={claimAnimationKey}
            status={status}
            onTogglePause={togglePause}
            onRestart={() => void startNewGame()}
            panelOpen={panel.open}
            onTogglePanel={panel.toggle}
          />
        }
        board={
          <Board
            cards={board}
            selectedCards={selectedCards}
            rejectedCards={rejectedCards}
            completedCards={autoReveal.cards}
            autoFilledCard={autoReveal.filled}
            completedLeaving={autoReveal.leaving}
            onCardClick={onCardClick}
            claiming={isStarting || clockPending}
            loading={isStarting}
            gameOver={isFinished}
            gameOverContent={showResults ? undefined : finishCard}
            paused={!isStarting && status === 'paused'}
            onResume={onResume}
            pausedNote="This game won’t count for the leaderboard."
          />
        }
        panel={
          <SidePanel open={panel.open} onClose={() => panel.setOpen(false)} title="Leaderboard" isDesktop={panel.isDesktop}>
            <SolitairePanel
              isFinished={isFinished}
              recentClaims={recentClaims}
              leaderboard={scores.leaderboard}
              personalBest={scores.personalBest}
              scoresLoading={scores.loading}
              scoresError={scores.error}
              personalBestError={scores.personalBestError}
              onRetryScores={scores.refresh}
              period={period}
              leaderboardPeriod={scores.leaderboardPeriod}
              scoresStale={scores.stale}
              onPeriodChange={setPeriod}
            />
          </SidePanel>
        }
      />
    </>
  )
}

export default SolitaireGame
