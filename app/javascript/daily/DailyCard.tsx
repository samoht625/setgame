import React, { useEffect, useId, useRef, useState } from 'react'
import { formatTime } from '../solitaire/time'
import { track } from '../lib/analytics'
import {
  formatRankSummary,
  ordinal,
  shareLink,
  yesterdayRankShareLink,
  type DailyShare
} from '../lib/daily'
import MarkGrid from '../components/MarkGrid'
import type { DailyEntry, DailyStatus, YesterdayStanding } from '../lib/solo_api'
import DailyCompare from './DailyCompare'
import { DailyStandings } from './DailyPanel'
import NextDealCountdown from './NextDealCountdown'
import { primaryButton, secondaryButton, secondaryButtonSmall } from '../lib/buttons'
import { openReminderDialog } from '../components/ReminderDialog'
import { signedInEmail, signInEnabled } from '../lib/player_id'
import { useReminder } from '../hooks/useReminder'
import ResultsEmailCapture from './ResultsEmailCapture'
import InstallPrompt from './InstallPrompt'
import StreakPill from './StreakPill'
import { installDue, noteFinishDay, type InstallKind } from '../lib/install'
import { CARD_SLOT, CARD_TITLE } from './cardSlot'
export { primaryButton, secondaryButton }

const LEADERBOARD_SIZE = 10

interface DailyCardProps {
  number: number
  /** Which daily mode this card belongs to. */
  kind?: 'daily' | 'puzzle'
  /** Null when today's try was started but never finished. */
  result: (DailyShare & { rank?: number; total?: number }) | null
  streak: number
  /** What became of a just-finished run that isn't on the leaderboard. */
  note?: React.ReactNode
  /** The run is on its way to the server: said where the rank will be. */
  submitting?: boolean
  status: DailyStatus | null
  statusError: boolean
  onRetryStatus: () => void
  playerId: string
  onShare?: () => void
  shareNote: string | null
  onNextDeal: () => void
  /** The result shown is from an earlier day (a run finished after midnight), so today's deal is already open. */
  stale?: boolean
  /** Set when the player's score is Anonymous and they can put a name on it. */
  onNameScore?: (name: string) => Promise<boolean>
  /** Heading; defaults to the Daily Deal's. */
  title?: string
  /** The other daily mode, offered next to Share. */
  next?: { href: string; label: string }
  /** What rolls over at midnight, e.g. "deal" or "puzzle". */
  noun?: string
  emptyText?: string
  /** What the grid of squares under the time shows, for screen readers. */
  marksLabel?: string
  /** The time on the shared link this deal was started from. */
  rivalMs?: number
}

/** What the Daily Deal (and the Puzzle) show once today's try is used: the result, today's leaderboard and what's next. */
const DailyCard: React.FC<DailyCardProps> = ({
  number, kind = 'daily', result, streak, note, submitting = false, status, statusError, onRetryStatus, playerId, onShare, shareNote, onNextDeal, stale = false, onNameScore,
  title, next = { href: '/', label: 'Puzzle' }, noun = 'deal', emptyText, marksLabel = 'Your pace on each set', rivalMs
}) => {
  const titleId = useId()
  const reminder = useReminder()
  const signedIn = Boolean(signedInEmail())
  const showEmailCapture = signInEnabled() && !signedIn && Boolean(result) && !stale
  const offerReminder = signedIn && !reminder?.enabled && !stale
  // On a phone that can install, from the second day with a finish, offer Add to Home Screen.
  const finished = Boolean(result) && !stale
  const [install, setInstall] = useState<InstallKind | null>(null)
  useEffect(() => {
    if (!finished || install) return
    noteFinishDay()
    setInstall(installDue())
  }, [finished])
  const [comparing, setComparing] = useState<DailyEntry | null>(null)
  const [yesterdayNote, setYesterdayNote] = useState<string | null>(null)
  const yesterdayNoteTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null)
  useEffect(() => () => {
    if (yesterdayNoteTimerRef.current) clearTimeout(yesterdayNoteTimerRef.current)
  }, [])

  // Other finishers' runs are only for a player who has finished this deal too.
  const canCompare = !stale && Boolean(status?.me.result?.replay)
  const compare = (entry: DailyEntry) => {
    setComparing(entry)
    track('daily_compare', { rank: status!.leaderboard.indexOf(entry) + 1 })
  }
  const staleRank = stale && result?.rank !== undefined && result.total !== undefined ? `${ordinal(result.rank)} of ${result.total}` : ''
  const yesterday = !stale ? status?.me.yesterday ?? null : null

  const shareYesterday = async (item: YesterdayStanding) => {
    const outcome = await shareLink(yesterdayRankShareLink({
      kind: item.kind,
      number: item.number,
      elapsedMs: item.elapsed_ms,
      rank: item.rank,
      total: item.total,
      percentile: item.percentile,
      medianMs: item.median_ms,
      bestMs: item.best_ms,
      streak: item.streak,
      marks: item.marks,
      token: item.share_token
    }))
    track('yesterday_rank_share', { kind: item.kind, outcome })
    if (outcome === 'shared' || outcome === 'cancelled') return
    if (yesterdayNoteTimerRef.current) clearTimeout(yesterdayNoteTimerRef.current)
    setYesterdayNote(outcome === 'copied' ? 'Yesterday’s rank copied' : 'Couldn’t copy yesterday’s rank')
    yesterdayNoteTimerRef.current = setTimeout(() => setYesterdayNote(null), 3000)
  }

  return (
    <main className={`${CARD_SLOT} pb-safe`}>
      <section
        aria-labelledby={titleId}
        data-game-card="result"
        className="overflow-hidden rounded-2xl border border-neutral-200 bg-white text-center shadow-sm dark:border-neutral-600 dark:bg-neutral-900"
      >
        <div className="px-5 pb-4 pt-4">
          {/* The page's own heading is in the view (home/daily, home/puzzle); this is the card's. */}
          <h2 id={titleId} data-card-title className={CARD_TITLE}>
            {title ?? `Daily Deal #${number}`}
          </h2>
          {result ? (
            <>
              <div className="mt-1 text-4xl font-semibold tabular-nums tracking-tight text-neutral-900 dark:text-neutral-100">
                {formatTime(result.elapsedMs)}
              </div>
              <p className="mt-0.5 min-h-5 text-sm text-neutral-500 dark:text-neutral-400" data-rank-status={stale ? 'final' : 'pending'}>
                {submitting ? (
                  <span role="status" className="text-xs">Submitting…</span>
                ) : staleRank ? (
                  <span>{staleRank}</span>
                ) : (
                  <span>Your rank: pending, results at 12:15 AM PT</span>
                )}
              </p>
              {showEmailCapture && <ResultsEmailCapture kind={kind} day={status?.date} />}
              {/* Room for the Daily Deal's three rows of squares, whichever game this is and before they're in:
                  what's under them is at one height on both games' cards. */}
              {(result.marks || !stale) && (
                <div className="mt-1.5 flex min-h-14 items-center justify-center">
                  {result.marks && <MarkGrid marks={result.marks} label={marksLabel} />}
                </div>
              )}
              {rivalMs !== undefined && <RivalLine mine={result.elapsedMs} theirs={rivalMs} />}
              {/* A finish makes a streak, so its row is there before the server has counted it. */}
              {(streak > 0 || !stale) && (
                <div className="mt-3 flex min-h-6 justify-center">
                  {streak > 0 && <StreakPill streak={streak} />}
                </div>
              )}
            </>
          ) : (
            <>
              <p className="mt-2 text-sm font-medium text-neutral-900 dark:text-neutral-100">You’ve used today’s try.</p>
              <p className="mt-1 text-xs text-neutral-500 dark:text-neutral-400">It wasn’t finished, so it isn’t on the leaderboard.</p>
              {streak > 0 && <StreakPill streak={streak} className="mt-3" />}
            </>
          )}
          {note}
          <div className="mt-4 flex gap-2">
            {onShare && (
              <button type="button" onClick={onShare} className={`${primaryButton} flex-1`}>
                Share
              </button>
            )}
            <a href={next.href} className={`${onShare ? secondaryButton : primaryButton} inline-flex flex-1 items-center justify-center`}>
              {next.label}
            </a>
          </div>
          {shareNote && <p role="status" className="mt-2 text-xs text-neutral-600 dark:text-neutral-300">{shareNote}</p>}
          {result && offerReminder && (
            <button
              type="button"
              onClick={() => openReminderDialog()}
              className="mt-2 inline-flex min-h-9 cursor-pointer items-center gap-1.5 rounded-full px-3 text-xs font-medium text-neutral-500 transition-colors hover:bg-neutral-100 hover:text-neutral-800 dark:text-neutral-400 dark:hover:bg-neutral-800 dark:hover:text-neutral-100"
            >
              <BellIcon />
              Email me results at 12:15 AM PT
            </button>
          )}
          {yesterday && (
            <YesterdayRankCard
              standing={yesterday}
              onShare={() => void shareYesterday(yesterday)}
              note={yesterdayNote}
            />
          )}
        </div>

        <div className="border-t border-neutral-100 px-5 py-4 text-left dark:border-neutral-700">
          <DailyStandings
            status={status}
            error={statusError}
            onRetry={onRetryStatus}
            playerId={playerId}
            limit={LEADERBOARD_SIZE}
            label="Leaderboard"
            onNameScore={onNameScore}
            onCompare={canCompare ? compare : undefined}
            emptyText={emptyText}
            aside={status ? (
              <NextDealCountdown nextAt={status.next_at} noun={noun} stale={stale} onNextDeal={onNextDeal} />
            ) : undefined}
          />
          <div className="-mb-1.5 mt-2 flex justify-center">
            <a
              href="/archive"
              data-archive-link
              className="inline-flex min-h-9 items-center rounded-full px-3 text-xs font-medium text-neutral-600 transition-colors hover:bg-neutral-100 hover:text-neutral-900 dark:text-neutral-300 dark:hover:bg-neutral-800 dark:hover:text-neutral-100"
            >
              Play a past day
            </a>
          </div>
        </div>
        {install && <InstallPrompt kind={install} />}
        {comparing && status && (
          <DailyCompare date={status.date} number={status.number} opponent={comparing} onClose={() => setComparing(null)} />
        )}
      </section>
    </main>
  )
}

/** Compact share card displaying yesterday's final rank, percentile, and time comparison. */
const YesterdayRankCard: React.FC<{ standing: YesterdayStanding; onShare: () => void; note: string | null }> = ({ standing, onShare, note }) => {
  const label = standing.kind === 'puzzle' ? `Puzzle #${standing.number}` : `Daily Deal #${standing.number}`
  const rankText = formatRankSummary(standing.rank, standing.total, standing.percentile)

  return (
    <div
      data-yesterday-card
      className="mt-3 rounded-xl border border-neutral-200 bg-neutral-50/70 px-3.5 py-2.5 text-left dark:border-neutral-700 dark:bg-neutral-800/50"
    >
      <div className="flex items-center justify-between gap-2">
        <div className="min-w-0">
          <p className="text-[11px] font-medium uppercase tracking-wide text-neutral-500 dark:text-neutral-400">
            Yesterday · {label}
          </p>
          <p className="mt-0.5 text-sm font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">
            {rankText}
          </p>
          <p className="mt-0.5 text-xs tabular-nums text-neutral-500 dark:text-neutral-400">
            {formatTime(standing.elapsed_ms)}
            {standing.median_ms !== null && ` · Median ${formatTime(standing.median_ms)}`}
            {standing.best_ms !== null && ` · Best ${formatTime(standing.best_ms)}`}
          </p>
        </div>
        <button type="button" onClick={onShare} className={`${secondaryButtonSmall} shrink-0 cursor-pointer`}>
          Share rank
        </button>
      </div>
      {note && <p role="status" className="mt-1.5 text-xs text-neutral-600 dark:text-neutral-300">{note}</p>}
    </div>
  )
}

/** How this result did against the shared one the player came in on. */
const RivalLine: React.FC<{ mine: number; theirs: number }> = ({ mine, theirs }) => {
  const gap = formatTime(Math.abs(theirs - mine))
  const text = mine < theirs ? `You beat your friend’s ${formatTime(theirs)} by ${gap}` : mine === theirs ? `A tie with your friend’s ${formatTime(theirs)}` : `Your friend’s ${formatTime(theirs)} holds, by ${gap}`
  return <p data-rival className="mt-2 text-sm font-medium text-neutral-800 dark:text-neutral-100">{text}</p>
}

const BellIcon: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" className="h-3.5 w-3.5">
    <path d="M6 8a6 6 0 1 1 12 0c0 7 3 9 3 9H3s3-2 3-9" />
    <path d="M10.3 21a1.94 1.94 0 0 0 3.4 0" />
  </svg>
)

export default DailyCard
