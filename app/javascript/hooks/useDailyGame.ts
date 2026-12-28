import { useCallback, useEffect, useRef, useState } from 'react'
import { withTimeout } from '../lib/abort'
import { afterNextPaint } from '../lib/after_paint'
import { seconds, track } from '../lib/analytics'
import { isStatusFresh, knownStatus, sharedResult } from '../lib/boot'
import { DAY_CLOSED_ERROR, LATE_RUN_TOAST, dailyDate, dayClosed, shareLink, type DailyShare, type ShareLink } from '../lib/daily'
import { getPlayerId } from '../lib/player_id'
import { onNameChange, saveName } from '../lib/player_name'
import { RUN_SAVE_KEYS, type DailyKind } from '../lib/run_saves'
import type { DailyStatus } from '../lib/solo_api'
import { useAutoCompleteReveal } from './useAutoCompleteReveal'
import { useFeedback } from './useFeedback'
import { useSidePanel } from './useSidePanel'

// 'late': finished after its day closed at 12:15 AM PT.
export type Submission = 'pending' | 'submitted' | 'rejected' | 'late'

/** What the Daily Deal's and the Puzzle's saved runs have in common. */
export type RankedRun = {
  date: string
  number: number
  gameId: string
  status: 'playing' | 'finished'
  startedAtMs: number
  elapsedMs: number
  misses: number
  submission?: Submission
  /** The friend's time on the shared link this run was started from. */
  rivalMs?: number
}

export type SubmitOutcome = { ok: true } | { ok: false; error: string; retryable: boolean }

export const EMPTY_CARDS: number[] = []
const RETRY_DELAYS_MS = [5_000, 15_000, 30_000, 60_000]

export function isRankedRun(value: unknown): value is RankedRun {
  if (!value || typeof value !== 'object') return false
  const run = value as RankedRun
  return (
    typeof run.date === 'string' &&
    Number.isInteger(run.number) &&
    typeof run.gameId === 'string' &&
    (run.status === 'playing' || run.status === 'finished') &&
    Number.isFinite(run.startedAtMs) &&
    Number.isFinite(run.elapsedMs) &&
    Number.isInteger(run.misses)
  )
}

/** Today's run, or yesterday's while that day is still open and the run is unfinished or waiting to be sent. */
export function keepRun(run: RankedRun, today = dailyDate()): boolean {
  return run.date === today || ((run.status === 'playing' || run.submission === 'pending') && !dayClosed(run.date))
}

export function readSave(kind: DailyKind): unknown {
  try {
    return JSON.parse(localStorage.getItem(RUN_SAVE_KEYS[kind]) || 'null')
  } catch {
    return null
  }
}

export function writeSave(kind: DailyKind, value: unknown): void {
  try {
    localStorage.setItem(RUN_SAVE_KEYS[kind], JSON.stringify(value))
  } catch {
    // Ignore storage failures
  }
}

type Options<R extends RankedRun> = {
  kind: DailyKind
  load: () => R | null
  store: (run: R | null) => void
  setsFound: (run: R) => number
  fetchStatus: (signal: AbortSignal) => Promise<DailyStatus>
  send: (run: R) => Promise<SubmitOutcome>
  nameRun: (gameId: string, name: string) => Promise<boolean>
  shareLinkFor: (result: DailyShare) => ShareLink
  fallbackMarks?: (run: R) => string | undefined
  /** Called when the page is hidden mid-run, or a finished run is refused. */
  onLeave?: (run: R) => void
}

/** The state and lifecycle both daily games share: the saved run, today's status, submitting, sharing and naming. */
export function useDailyGame<R extends RankedRun>(options: Options<R>) {
  const { kind, load, store, setsFound, fetchStatus, send, nameRun, shareLinkFor, fallbackMarks, onLeave } = options
  const panel = useSidePanel()
  const [run, setRun] = useState<R | null>(load)
  const runRef = useRef(run)
  const [status, setStatus] = useState<DailyStatus | null>(() => knownStatus(kind))
  const [statusError, setStatusError] = useState(false)
  const [statusRevision, setStatusRevision] = useState(0)
  const [starting, setStarting] = useState(false)
  const [clockPending, setClockPending] = useState(false)
  const [submitting, setSubmitting] = useState(false)
  const submittingRef = useRef(false)
  const [selectedCards, setSelectedCards] = useState<number[]>(EMPTY_CARDS)
  const autoReveal = useAutoCompleteReveal()
  const feedback = useFeedback()
  const { showToast } = feedback
  const [claimAnimationKey, setClaimAnimationKey] = useState(0)
  const [shareNote, setShareNote] = useState<string | null>(null)
  const shareNoteTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null)
  const namedRef = useRef<string | null>(null)
  const showingTimes = panel.open
  const showedTimesRef = useRef(showingTimes)
  const playerId = getPlayerId()
  const [shared] = useState(() => sharedResult(kind))

  const putRun = (next: R | null) => {
    runRef.current = next
    setRun(next)
    store(next)
  }

  const refreshStatus = useCallback(() => setStatusRevision(value => value + 1), [])

  useEffect(() => {
    if (statusRevision === 0 && isStatusFresh(kind)) return
    const request = new AbortController()
    const { signal, cleanup } = withTimeout(10000, request.signal)
    fetchStatus(signal)
      .then(data => {
        if (request.signal.aborted) return
        setStatus(data)
        setStatusError(false)
      })
      .catch(() => {
        if (!request.signal.aborted) setStatusError(true)
      })
      .finally(cleanup)
    return () => {
      request.abort()
      cleanup()
    }
  }, [statusRevision])

  useEffect(() => {
    if (showingTimes && !showedTimesRef.current) refreshStatus()
    showedTimesRef.current = showingTimes
  }, [showingTimes])

  useEffect(() => {
    if (shared) track('shared_landing', { mode: kind })
  }, [shared])

  useEffect(() => () => {
    if (shareNoteTimeoutRef.current) clearTimeout(shareNoteTimeoutRef.current)
  }, [])

  // A fresh board's clock starts once its cards are on screen.
  useEffect(() => {
    if (!clockPending) return
    return afterNextPaint(() => {
      const current = runRef.current
      if (current?.status === 'playing' && setsFound(current) === 0) putRun({ ...current, startedAtMs: Date.now() })
      setClockPending(false)
    })
  }, [clockPending])

  const isPlaying = run?.status === 'playing' && !clockPending
  useEffect(() => {
    if (!isPlaying) return
    const reportedKey = `setgame_${kind}_quit_reported`
    const onPageHide = () => {
      const current = runRef.current
      if (current?.status !== 'playing') return
      const key = `${current.date}:${current.gameId}`
      let reported = false
      try {
        reported = sessionStorage.getItem(reportedKey) === key
        sessionStorage.setItem(reportedKey, key)
      } catch {
        // Without session storage a reload may report the same quit twice.
      }
      if (!reported) {
        track('game_quit', { mode: kind, reason: 'page_hide', sets: setsFound(current), seconds: seconds(Date.now() - current.startedAtMs) })
      }
      onLeave?.(current)
    }
    const onVisibilityChange = () => {
      const current = runRef.current
      if (document.visibilityState === 'hidden' && current?.status === 'playing') onLeave?.(current)
    }
    window.addEventListener('pagehide', onPageHide)
    document.addEventListener('visibilitychange', onVisibilityChange)
    return () => {
      window.removeEventListener('pagehide', onPageHide)
      document.removeEventListener('visibilitychange', onVisibilityChange)
    }
  }, [isPlaying])

  const submit = async (finished: R) => {
    if (submittingRef.current) return
    submittingRef.current = true
    setSubmitting(true)
    const res = await send(finished)
    submittingRef.current = false
    setSubmitting(false)
    const latest = runRef.current
    if (latest?.gameId !== finished.gameId) return
    const late = !res.ok && res.error === DAY_CLOSED_ERROR
    putRun({ ...latest, submission: res.ok ? 'submitted' : res.retryable ? 'pending' : late ? 'late' : 'rejected' })
    // A late run's day is over: the card moves on to today's standings.
    if (res.ok || late) refreshStatus()
    if (!res.ok && !res.retryable) {
      showToast(late ? LATE_RUN_TOAST : 'This run couldn’t be verified', 'error')
      onLeave?.(latest)
    }
  }

  const submitRef = useRef(submit)
  submitRef.current = submit

  // A result the server hasn't taken is sent again on its own: at once after a
  // reload, then with growing gaps, and whenever the connection comes back.
  const pendingId = run?.status === 'finished' && run.submission === 'pending' ? run.gameId : null
  const loadedPendingRef = useRef(pendingId)
  useEffect(() => {
    if (!pendingId) return
    let attempt = 0
    let timer: ReturnType<typeof setTimeout>
    const retry = () => {
      const current = runRef.current
      if (current?.gameId === pendingId && current.submission === 'pending') void submitRef.current(current)
    }
    const schedule = () => {
      timer = setTimeout(() => {
        retry()
        schedule()
      }, RETRY_DELAYS_MS[Math.min(attempt++, RETRY_DELAYS_MS.length - 1)])
    }
    if (loadedPendingRef.current === pendingId) retry()
    loadedPendingRef.current = null
    schedule()
    window.addEventListener('online', retry)
    return () => {
      clearTimeout(timer)
      window.removeEventListener('online', retry)
    }
  }, [pendingId])

  const share = async (result: DailyShare) => {
    const outcome = await shareLink(shareLinkFor(result))
    track(`${kind}_share`, { outcome })
    if (outcome === 'shared' || outcome === 'cancelled') return
    if (shareNoteTimeoutRef.current) clearTimeout(shareNoteTimeoutRef.current)
    setShareNote(outcome === 'copied' ? 'Result copied — paste it anywhere' : 'Couldn’t copy your result')
    shareNoteTimeoutRef.current = setTimeout(() => setShareNote(null), 3000)
  }

  const goToToday = () => {
    autoReveal.cancel()
    putRun(null)
    setStatus(null)
    refreshStatus()
  }

  const serverResult = status?.me.result ?? null
  const finishedRun = run?.status === 'finished' ? run : null
  const statusMatchesRun = status !== null && finishedRun !== null && status.date === finishedRun.date
  // A run finished after midnight shows yesterday's result while today's game is already open.
  const staleRun = finishedRun !== null && (finishedRun.submission === 'late' || (status !== null && status.date !== finishedRun.date))
  const result: DailyShare | null = finishedRun
    ? {
        number: finishedRun.number,
        elapsedMs: finishedRun.elapsedMs,
        rank: statusMatchesRun ? serverResult?.rank : undefined,
        total: statusMatchesRun ? serverResult?.total : undefined,
        streak: statusMatchesRun ? serverResult?.streak : undefined,
        token: statusMatchesRun ? serverResult?.share_token : undefined,
        marks: (statusMatchesRun ? serverResult?.marks : undefined) ?? fallbackMarks?.(finishedRun)
      }
    : status && serverResult
      ? {
          number: status.number,
          elapsedMs: serverResult.elapsed_ms,
          rank: serverResult.rank,
          total: serverResult.total,
          streak: serverResult.streak,
          token: serverResult.share_token,
          marks: serverResult.marks
        }
      : null
  const streak = status && (!run || run.date === status.date) ? status.me.streak : 0
  const number = run?.number ?? status?.number
  // The player's own score for today exists on the server, so a name can still be put on it.
  const namedRun = finishedRun && statusMatchesRun && finishedRun.submission === 'submitted' ? finishedRun : null
  const myEntry = status?.leaderboard.find(entry => entry.player_id === playerId)
  const myScoreName = myEntry ? myEntry.display_name : serverResult?.display_name

  const nameScore = async (name: string): Promise<boolean> => {
    if (!namedRun) return false
    const ok = await nameRun(namedRun.gameId, name)
    if (!ok) return false
    namedRef.current = name
    saveName(name)
    setStatus(current => current && {
      ...current,
      leaderboard: current.leaderboard.map(entry => (entry.player_id === playerId ? { ...entry, display_name: name } : entry)),
      me: { ...current.me, result: current.me.result && { ...current.me.result, display_name: name } }
    })
    track(`${kind}_name`, { from: 'card' })
    refreshStatus()
    return true
  }

  // A name changed elsewhere (the menu) also goes on today's score.
  const nameScoreRef = useRef(nameScore)
  nameScoreRef.current = nameScore
  useEffect(() => onNameChange(name => {
    if (namedRef.current === name) return
    void nameScoreRef.current(name)
  }), [])

  return {
    ...feedback,
    panel,
    run,
    runRef,
    putRun,
    status,
    statusError,
    refreshStatus,
    starting,
    setStarting,
    clockPending,
    setClockPending,
    submitting,
    submit,
    selectedCards,
    setSelectedCards,
    autoReveal,
    claimAnimationKey,
    bumpClaims: () => setClaimAnimationKey(value => value + 1),
    playerId,
    shared,
    isPlaying,
    share,
    shareNote,
    goToToday,
    finishedRun,
    staleRun,
    result,
    streak,
    number,
    onNameScore: namedRun && serverResult && !myScoreName ? nameScore : undefined
  }
}
