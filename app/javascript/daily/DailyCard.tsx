import React, { useEffect, useId, useState } from 'react'
import { formatTime } from '../solitaire/time'
import { track } from '../lib/analytics'
import { archivedNumber, formatRankSummary, type DailyShare } from '../lib/daily'
import MarkGrid from '../components/MarkGrid'
import type { DailyEntry, DailyStatus } from '../lib/solo_api'
import DailyCompare from './DailyCompare'
import { DailyStandings } from './DailyPanel'
import NextDealCountdown from './NextDealCountdown'
import { primaryButton, secondaryButton } from '../lib/buttons'
import ResultsEmailLine from './ResultsEmailLine'
import InstallPrompt from './InstallPrompt'
import StreakPill from './StreakPill'
import { installDue, noteFinishDay, type InstallKind } from '../lib/install'
import { CARD_SLOT, CARD_TITLE } from './cardSlot'
export { primaryButton, secondaryButton }

const LEADERBOARD_SIZE = 10

// The card's quiet links, under the leaderboard.
const quietLink = 'inline-flex min-h-9 items-center rounded-full px-3 text-xs font-medium text-neutral-600 transition-colors hover:bg-neutral-100 hover:text-neutral-900 dark:text-neutral-300 dark:hover:bg-neutral-800 dark:hover:text-neutral-100'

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

/**
 * What the Daily Deal (and the Puzzle) show once today's try is used. The
 * card is about today: the time, where it stands right now, the streak,
 * Share and today's leaderboard. A day's final result is the 12:15 AM PT
 * email's and its archive page's to tell, so yesterday's is a link here.
 */
const DailyCard: React.FC<DailyCardProps> = ({
  number, kind = 'daily', result, streak, note, submitting = false, status, statusError, onRetryStatus, playerId, onShare, shareNote, onNextDeal, stale = false, onNameScore,
  title, next = { href: '/', label: 'Puzzle' }, noun = 'deal', emptyText, marksLabel = 'Your pace on each set', rivalMs
}) => {
  const titleId = useId()
  // On a phone that can install, from the second day with a finish, offer Add to Home Screen.
  const finished = Boolean(result) && !stale
  const [install, setInstall] = useState<InstallKind | null>(null)
  useEffect(() => {
    if (!finished || install) return
    noteFinishDay()
    setInstall(installDue())
  }, [finished])
  const [comparing, setComparing] = useState<DailyEntry | null>(null)

  // Other finishers' runs are only for a player who has finished this deal too.
  const canCompare = !stale && Boolean(status?.me.result?.replay)
  const compare = (entry: DailyEntry) => {
    setComparing(entry)
    track('daily_compare', { rank: status!.leaderboard.indexOf(entry) + 1 })
  }
  // A day's rank moves until it closes at 12:15 AM PT. A run still on screen after midnight has yesterday's.
  const past = stale && status?.me.yesterday?.number === result?.number ? status?.me.yesterday : null
  const rank = past ?? (result?.rank !== undefined && result.total !== undefined ? { rank: result.rank, total: result.total } : null)
  const final = stale && Boolean(status) && archivedNumber(number, status!.number)
  // Yesterday's final result is on its archive page, once that day has closed.
  const yesterday = !stale ? status?.me.yesterday ?? null : null
  const yesterdayHref = yesterday && status && archivedNumber(yesterday.number, status.number)
    ? `/${yesterday.kind === 'puzzle' ? 'puzzle' : 'daily'}/${yesterday.number}`
    : null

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
              <p
                data-rank-status={submitting || !rank ? 'unknown' : final ? 'final' : 'live'}
                className="mt-1 min-h-5 text-sm tabular-nums text-neutral-600 dark:text-neutral-300"
              >
                {submitting ? (
                  <span role="status" className="text-xs">Submitting…</span>
                ) : rank && stale ? (
                  <span>{formatRankSummary(rank.rank, rank.total, past?.percentile)}</span>
                ) : rank ? (
                  <span>
                    <span className="font-semibold text-neutral-900 dark:text-neutral-100">#{rank.rank}</span> of {rank.total} so far today
                  </span>
                ) : null}
              </p>
              {!stale && <ResultsEmailLine kind={kind} day={status?.date} />}
              {/* Room for the Daily Deal's three rows of squares, whichever game this is and before they're in:
                  what's under them is at one height on both games' cards. */}
              {(result.marks || !stale) && (
                <div className="mt-1 flex min-h-14 items-center justify-center">
                  {result.marks && <MarkGrid marks={result.marks} label={marksLabel} />}
                </div>
              )}
              {rivalMs !== undefined && <RivalLine mine={result.elapsedMs} theirs={rivalMs} />}
              {/* A finish makes a streak, so its row is there before the server has counted it. */}
              {(streak > 0 || !stale) && (
                <div className="mt-2 flex min-h-6 justify-center">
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
        </div>

        <div data-standings className="border-t border-neutral-100 px-5 py-4 text-left dark:border-neutral-700">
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
          <nav aria-label="Past days" className="-mb-1.5 mt-2 flex flex-wrap justify-center gap-x-1">
            {yesterdayHref && (
              <a href={yesterdayHref} data-yesterday-link className={quietLink} onClick={() => track('yesterday_result_open', { kind })}>
                Yesterday’s result
              </a>
            )}
            <a href="/archive" data-archive-link className={quietLink}>
              Play a past day
            </a>
          </nav>
        </div>
        {install && <InstallPrompt kind={install} />}
        {comparing && status && (
          <DailyCompare date={status.date} number={status.number} opponent={comparing} onClose={() => setComparing(null)} />
        )}
      </section>
    </main>
  )
}

/** How this result did against the shared one the player came in on. */
const RivalLine: React.FC<{ mine: number; theirs: number }> = ({ mine, theirs }) => {
  const gap = formatTime(Math.abs(theirs - mine))
  const text = mine < theirs ? `You beat your friend’s ${formatTime(theirs)} by ${gap}` : mine === theirs ? `A tie with your friend’s ${formatTime(theirs)}` : `Your friend’s ${formatTime(theirs)} holds, by ${gap}`
  return <p data-rival className="mt-2 text-sm font-medium text-neutral-800 dark:text-neutral-100">{text}</p>
}

export default DailyCard
