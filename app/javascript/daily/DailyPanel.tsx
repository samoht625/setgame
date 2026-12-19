import React, { useEffect, useId, useRef, useState } from 'react'
import { secondaryButtonSmall } from '../lib/buttons'
import NameEditor from '../components/NameEditor'
import { getSavedName } from '../lib/player_name'
import LeaderboardList, { OWN_ROW, ROW_NAME } from '../components/LeaderboardList'
import { SectionLabel } from '../solitaire/SolitairePanel'
import { formatTime } from '../solitaire/time'
import NextDealCountdown from './NextDealCountdown'
import type { DailyEntry, DailyStatus, DayTimeStats } from '../lib/solo_api'

interface DailyStandingsProps {
  status: DailyStatus | null
  error: boolean
  onRetry: () => void
  playerId: string
  /** Show only the top of the leaderboard (the player's own row is always shown). */
  limit?: number
  /** Heading over the list; defaults to the deal's number. */
  label?: string
  /** Set when the player can put a name on their own (Anonymous) score. */
  onNameScore?: (name: string) => Promise<boolean>
  /** Set when the player has a finished run to compare against other finishers'. */
  onCompare?: (entry: DailyEntry) => void
  /** Shown while nobody has a time yet. */
  emptyText?: string
  /** Replaces the finisher count at the right of the heading (e.g. the countdown). */
  aside?: React.ReactNode
}

// Rows without a compare control keep its width, so the times stay in one column.
const compareSlot = 'flex h-8 w-8 shrink-0 -my-1.5 -mr-1'

const CompareButton: React.FC<{ entry: DailyEntry; onCompare: (entry: DailyEntry) => void }> = ({ entry, onCompare }) => (
  <button
    type="button"
    onClick={() => onCompare(entry)}
    aria-label={`Compare with ${entry.display_name || 'Anonymous'}`}
    title="Compare"
    className={`${compareSlot} items-center justify-center rounded-full text-[11px] font-semibold text-neutral-500 transition-colors hover:bg-neutral-100 hover:text-neutral-900 dark:text-neutral-400 dark:hover:bg-neutral-800 dark:hover:text-neutral-100`}
  >
    vs
  </button>
)

/**
 * The name in the player's own row while it has none: what the row is
 * called now, and the way to change that, as one thing to tap. Nothing is
 * focused until it's tapped, so a phone keyboard doesn't cover the result.
 */
const NameAction = React.forwardRef<HTMLButtonElement, { name: string; onOpen: () => void }>(({ name, onOpen }, ref) => (
  <button
    ref={ref}
    type="button"
    onClick={onOpen}
    aria-label="Add your name"
    // The row is 32px tall; the tap reaches 6px past it on each side, over the neighbours' names.
    className="relative -my-1.5 -ml-1.5 flex min-h-8 min-w-0 flex-1 cursor-pointer items-center gap-1 rounded-md px-1.5 text-left transition-colors after:absolute after:inset-x-0 after:-inset-y-1.5 after:content-[''] hover:bg-neutral-200/70 dark:hover:bg-neutral-700/70"
  >
    <span className="truncate text-sm font-medium text-neutral-500 max-[359px]:hidden dark:text-neutral-400">{name}</span>
    <span aria-hidden="true" className="text-xs text-neutral-400 max-[359px]:hidden dark:text-neutral-500">·</span>
    <span className="shrink-0 text-xs font-medium text-neutral-900 dark:text-neutral-100">Add your name</span>
  </button>
))
NameAction.displayName = 'NameAction'

/**
 * The name field, in the row where the name is and set in a name's type: it
 * takes the name's place, with the time still after it, until it's saved or
 * Escape is pressed.
 */
const NameField: React.FC<{ onSave: (name: string) => Promise<boolean>; onClose: () => void }> = ({ onSave, onClose }) => {
  const titleId = useId()
  return (
    <div role="group" aria-labelledby={titleId} className={`flex min-w-0 flex-1 text-left ${ROW_NAME}`}>
      <span id={titleId} className="sr-only">Add your name to the leaderboard</span>
      <NameEditor inline initial={getSavedName() ?? ''} onSave={onSave} onCancel={onClose} />
    </div>
  )
}

const SKELETON_ROWS = 5
const skeletonBar = 'h-3 rounded-full bg-neutral-100 dark:bg-neutral-800'

/**
 * The leaderboard while today's times are on their way: its heading and
 * rows at the size they'll have, so what's around it doesn't move when they
 * land. How many rows there will be isn't known, so it draws a few.
 */
const StandingsSkeleton: React.FC<{ label?: string; aside?: React.ReactNode }> = ({ label, aside }) => (
  <div role="status">
    <span className="sr-only">Loading times…</span>
    <div className="flex min-h-6 items-center justify-between gap-2">
      {label ? <SectionLabel>{label}</SectionLabel> : <span aria-hidden="true" className={`${skeletonBar} w-24`} />}
      {aside}
    </div>
    <div aria-hidden="true" className="mt-2 space-y-0.5">
      {Array.from({ length: SKELETON_ROWS }, (_, index) => (
        <div key={index} className="flex items-center gap-2.5 px-2 py-1.5">
          <span className="h-5 w-5 shrink-0 rounded-full bg-neutral-100 dark:bg-neutral-800" />
          <span className={`${skeletonBar} w-24`} />
          <span className={`${skeletonBar} ml-auto w-8`} />
        </div>
      ))}
    </div>
  </div>
)

const DayDistribution: React.FC<{ stats: DayTimeStats }> = ({ stats }) => {
  const hasQuartiles = stats.p25_ms !== null && stats.p75_ms !== null
  return (
    <dl
      data-day-distribution
      className={`mt-2.5 flex items-center ${hasQuartiles ? 'justify-between' : 'justify-around'} gap-3 rounded-xl bg-neutral-50 px-3 py-2 text-center dark:bg-neutral-800/60`}
    >
      <div>
        <dt className="text-[10px] font-medium uppercase tracking-wide text-neutral-500 dark:text-neutral-400">Best</dt>
        <dd className="mt-0.5 text-sm font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">{formatTime(stats.best_ms)}</dd>
      </div>
      <div>
        <dt className="text-[10px] font-medium uppercase tracking-wide text-neutral-500 dark:text-neutral-400">Median</dt>
        <dd className="mt-0.5 text-sm font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">{formatTime(stats.median_ms)}</dd>
      </div>
      {hasQuartiles && (
        <div title="Middle 50% of finishers (25th to 75th percentile)">
          <dt className="text-[10px] font-medium uppercase tracking-wide text-neutral-500 dark:text-neutral-400">Q1–Q3</dt>
          <dd className="mt-0.5 text-sm font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">
            {formatTime(stats.p25_ms!)}–{formatTime(stats.p75_ms!)}
          </dd>
        </div>
      )}
    </dl>
  )
}

/** Today's leaderboard, with the player's row even when they are below the cut. */
export const DailyStandings: React.FC<DailyStandingsProps> = ({ status, error, onRetry, playerId, limit, label, onNameScore, onCompare, aside, emptyText = 'No times yet — clear today’s deal to take the top spot.' }) => {
  // The player's own name, being typed into their row.
  const [naming, setNaming] = useState(false)
  const nameActionRef = useRef<HTMLButtonElement | null>(null)
  const refocusRef = useRef(false)
  useEffect(() => {
    if (naming || !refocusRef.current) return
    refocusRef.current = false
    nameActionRef.current?.focus()
  }, [naming])
  const closeNaming = () => {
    refocusRef.current = true
    setNaming(false)
  }
  const saveName = async (name: string) => {
    const ok = await onNameScore!(name)
    if (ok) setNaming(false)
    return ok
  }

  if (!status) {
    return error ? (
      <div className="mt-2 rounded-xl border border-dashed border-neutral-200 px-3 py-4 text-center dark:border-neutral-600">
        <p role="status" className="text-xs text-neutral-600 dark:text-neutral-300">Could not load today’s times.</p>
        <button type="button" onClick={onRetry} className={`${secondaryButtonSmall} mt-2`}>Try again</button>
      </div>
    ) : (
      <StandingsSkeleton label={label} aside={aside} />
    )
  }

  const { result } = status.me
  const rankedBelowList = result && result.rank > status.leaderboard.length

  return (
    <div>
      <div className="flex min-h-6 items-center justify-between gap-2">
        <SectionLabel>{label ?? `Daily Deal #${status.number}`}</SectionLabel>
        {aside ?? (
          <span className="text-[11px] text-neutral-600 dark:text-neutral-300">
            {status.total} {status.total === 1 ? 'finisher' : 'finishers'}
          </span>
        )}
      </div>

      {status.stats && <DayDistribution stats={status.stats} />}

      {status.leaderboard.length === 0 ? (
        <div className="mt-2 rounded-xl border border-dashed border-neutral-200 px-3 py-6 text-center dark:border-neutral-600">
          <p className="text-xs text-neutral-600 dark:text-neutral-300">{emptyText}</p>
        </div>
      ) : (
        <LeaderboardList
          entries={status.leaderboard}
          highlight={entry => entry.player_id === playerId}
          limit={limit}
          renderName={onNameScore ? (entry: DailyEntry, isMine) => (
            !isMine || entry.display_name ? undefined
              : naming ? <NameField onSave={saveName} onClose={closeNaming} />
              : <NameAction ref={nameActionRef} name="Anonymous" onOpen={() => setNaming(true)} />
          ) : undefined}
          renderAction={onCompare ? (entry: DailyEntry, isMine) => (
            !isMine && entry.replay ? <CompareButton entry={entry} onCompare={onCompare} /> : <span aria-hidden="true" className={compareSlot} />
          ) : undefined}
        />
      )}

      {rankedBelowList && (
        <div aria-current="true" className={`mt-1 flex items-start gap-2.5 rounded-lg px-2 py-1.5 ${OWN_ROW}`}>
          <span className="w-5 shrink-0 text-center text-[10px] font-semibold leading-5 tabular-nums text-neutral-600 dark:text-neutral-300">{result.rank}</span>
          {!onNameScore ? <span className={`min-w-0 flex-1 text-left ${ROW_NAME}`}>You</span>
            : naming ? <NameField onSave={saveName} onClose={closeNaming} />
            : <NameAction ref={nameActionRef} name="You" onOpen={() => setNaming(true)} />}
          <span className="shrink-0 text-sm font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">{formatTime(result.elapsed_ms)}</span>
          {onCompare && <span aria-hidden="true" className={compareSlot} />}
        </div>
      )}
    </div>
  )
}

interface DailyPanelProps {
  status: DailyStatus | null
  error: boolean
  onRetry: () => void
  playerId: string
  /** What rolls over at midnight, e.g. "deal" or "puzzle". */
  noun?: string
  label?: string
  emptyText?: string
}

/** Your streak, today's leaderboard and when the next deal lands. */
const DailyPanel: React.FC<DailyPanelProps> = ({ status, error, onRetry, playerId, noun = 'deal', label, emptyText }) => {
  if (!status) return <DailyStandings status={status} error={error} onRetry={onRetry} playerId={playerId} />

  const { streak } = status.me

  return (
    <div>
      <div className={`flex items-center justify-between rounded-lg px-2.5 py-1.5 ${
        streak > 0 ? 'bg-orange-50 text-orange-900 dark:bg-orange-950/40 dark:text-orange-200' : 'bg-neutral-50 text-neutral-600 dark:bg-neutral-800/50 dark:text-neutral-300'
      }`}>
        <span className="text-xs font-medium">Your streak</span>
        <span className="text-sm font-semibold tabular-nums">
          {streak > 0 && <span aria-hidden="true">🔥 </span>}{streak} {streak === 1 ? 'day' : 'days'}
        </span>
      </div>

      <div className="mt-4">
        <DailyStandings status={status} error={error} onRetry={onRetry} playerId={playerId} label={label} emptyText={emptyText} />
      </div>

      <p className="mt-4 text-[11px] leading-relaxed text-neutral-600 dark:text-neutral-300">
        <NextDealCountdown nextAt={status.next_at} noun={noun} variant="panel" /> · new {noun}s at midnight Pacific
      </p>
    </div>
  )
}

export default DailyPanel
