import React, { useEffect, useId, useState } from 'react'
import { formatTime } from '../solitaire/time'
import { track } from '../lib/analytics'
import { archivedNumber, topPercent, type DailyShare } from '../lib/daily'
import MarkGrid from '../components/MarkGrid'
import type { DailyEntry, DailyStatus } from '../lib/solo_api'
import DailyCompare from './DailyCompare'
import { DailyStandings } from './DailyPanel'
import NextDealCountdown from './NextDealCountdown'
import { primaryButton, quietButton, secondaryButton } from '../lib/buttons'
import { openFeedbackDialog } from '../components/FeedbackDialog'
import ResultsEmailLine from './ResultsEmailLine'
import InstallPrompt from './InstallPrompt'
import { installDue, noteFinishDay, type InstallKind } from '../lib/install'
import { CARD_SLOT, CARD_TITLE } from './cardSlot'
export { primaryButton, secondaryButton }

const LEADERBOARD_SIZE = 10

// The card's type: one size for what a number is (a rank, a streak) and one for what it means.
const statValue = 'flex items-center justify-center gap-1 text-lg font-semibold leading-7 tabular-nums'
const statInk = 'text-neutral-900 dark:text-neutral-100'
const statLabel = 'block text-xs leading-4 text-neutral-500 dark:text-neutral-400'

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
 * card is about today: the time and its squares, then where it stands right
 * now and the streak as two figures, Share and today's leaderboard. A day's
 * final result is the 12:15 AM PT email's and its archive page's to tell,
 * so the email is offered under the rank and yesterday's is a link here.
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
  const percent = rank ? topPercent(rank.rank, rank.total, past?.percentile) : null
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
              <div className="mt-1 text-5xl font-semibold leading-none tabular-nums tracking-tight text-neutral-900 dark:text-neutral-100">
                {formatTime(result.elapsedMs)}
              </div>
              {/* Room for the Daily Deal's three rows of squares, whichever game this is and before they're in:
                  what's under them is at one height on both games' cards. */}
              {(result.marks || !stale) && (
                <div className="my-1.5 flex min-h-14 items-center justify-center">
                  {result.marks && <MarkGrid marks={result.marks} label={marksLabel} size={kind === 'puzzle' ? 'large' : 'small'} />}
                </div>
              )}
              {/* A finish has a rank and makes a streak, so their row is there before the server has said either. */}
              {(!stale || rank || streak > 0) && (
                <div className={`flex justify-center gap-10 ${stale ? 'mt-2' : 'min-h-11'}`}>
                  {(submitting || rank) && (
                    <p data-rank-status={submitting || !rank ? 'unknown' : final ? 'final' : 'live'}>
                      {submitting || !rank ? (
                        <>
                          <span aria-hidden="true" className={`${statValue} text-neutral-300 dark:text-neutral-600`}>–</span>
                          <span role="status" className={statLabel}>Submitting…</span>
                        </>
                      ) : (
                        <>
                          <span className={`${statValue} ${statInk}`}>#{rank.rank}</span>{' '}
                          <span className={statLabel}>
                            of {rank.total}{stale ? percent !== null && ` · top ${percent}%` : ' so far today'}
                          </span>
                        </>
                      )}
                    </p>
                  )}
                  {streak > 0 && (
                    <p data-streak>
                      <span className={`${statValue} ${statInk}`}>
                        <FlameIcon />
                        {streak}
                      </span>{' '}
                      <span className={statLabel}>day streak</span>
                    </p>
                  )}
                </div>
              )}
              {rivalMs !== undefined && <RivalLine mine={result.elapsedMs} theirs={rivalMs} />}
              {!stale && <ResultsEmailLine kind={kind} day={status?.date} />}
            </>
          ) : (
            <>
              <p className="mt-2 text-sm font-medium text-neutral-900 dark:text-neutral-100">You’ve used today’s try.</p>
              <p className="mt-1 text-xs text-neutral-500 dark:text-neutral-400">It wasn’t finished, so it isn’t on the leaderboard.</p>
              {streak > 0 && (
                <p data-streak className="mt-3 flex items-center justify-center gap-1 text-xs text-neutral-500 dark:text-neutral-400">
                  <FlameIcon />
                  <span><span className="font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">{streak}</span> day streak</span>
                </p>
              )}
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
              <a href={yesterdayHref} data-yesterday-link className={quietButton} onClick={() => track('yesterday_result_open', { kind })}>
                Yesterday’s result
              </a>
            )}
            <a href="/archive" data-archive-link className={quietButton}>
              Play a past day
            </a>
          </nav>
        </div>
        {install && <InstallPrompt kind={install} />}
        {comparing && status && (
          <DailyCompare date={status.date} number={status.number} opponent={comparing} onClose={() => setComparing(null)} />
        )}
      </section>
      <div className="mt-2 flex justify-center">
        <button
          type="button"
          data-feedback-trigger
          onClick={() => openFeedbackDialog({ source: 'result', mode: kind })}
          className={quietButton}
        >
          Feedback
        </button>
      </div>
    </main>
  )
}

/** The streak's mark: flat and in one colour, where an emoji is glossy and different on every phone. */
const FlameIcon: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 20 20" fill="currentColor" className="size-4 shrink-0 text-orange-500 dark:text-orange-400">
    <path
      fillRule="evenodd"
      clipRule="evenodd"
      d="M13.5 4.938a7 7 0 1 1-9.006 1.737c.202-.257.59-.218.793.039.278.352.594.672.943.954.332.269.786-.049.773-.476a5.977 5.977 0 0 1 .572-2.759 6.026 6.026 0 0 1 2.486-2.665c.247-.14.55-.016.677.238A6.967 6.967 0 0 0 13.5 4.938ZM14 12a4 4 0 0 1-4 4c-1.913 0-3.52-1.398-3.91-3.182-.093-.429.44-.643.814-.413a4.043 4.043 0 0 0 1.601.564c.303.038.531-.24.51-.544a5.975 5.975 0 0 1 1.315-4.192.447.447 0 0 1 .431-.16A4.001 4.001 0 0 1 14 12Z"
    />
  </svg>
)

/** How this result did against the shared one the player came in on. */
const RivalLine: React.FC<{ mine: number; theirs: number }> = ({ mine, theirs }) => {
  const gap = formatTime(Math.abs(theirs - mine))
  const text = mine < theirs ? `You beat your friend’s ${formatTime(theirs)} by ${gap}` : mine === theirs ? `A tie with your friend’s ${formatTime(theirs)}` : `Your friend’s ${formatTime(theirs)} holds, by ${gap}`
  return <p data-rival className="mt-2 text-sm font-medium text-neutral-800 dark:text-neutral-100">{text}</p>
}

export default DailyCard
