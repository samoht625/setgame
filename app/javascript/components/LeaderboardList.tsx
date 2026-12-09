import React from 'react'
import type { LeaderboardEntry } from '../lib/solo_api'
import { formatTime } from '../solitaire/time'

// Gold / silver / bronze badges for the top three leaderboard ranks
const RANK_BADGES: string[] = [
  'bg-amber-100 text-amber-700 dark:bg-amber-900/60 dark:text-amber-300',
  'bg-neutral-200 text-neutral-600 dark:bg-neutral-700 dark:text-neutral-300',
  'bg-orange-100 text-orange-700 dark:bg-orange-900/60 dark:text-orange-300'
]

/** A name in a row. What edits a name in its row takes its type from this. */
export const ROW_NAME = 'text-sm font-medium text-neutral-900 dark:text-neutral-100'

/** The player's own row, wherever a leaderboard marks it. */
export const OWN_ROW = 'bg-neutral-100 dark:bg-neutral-800'

/** A rank at the start of a row: a medal for the first three, a plain number after. */
export const RankBadge: React.FC<{ rank: number }> = ({ rank }) => (
  <span
    className={`flex h-5 min-w-5 shrink-0 items-center justify-center rounded-full text-[10px] font-semibold tabular-nums ${
      RANK_BADGES[rank - 1] ?? 'text-neutral-600 dark:text-neutral-300'
    }`}
  >
    {rank}
  </span>
)

interface LeaderboardListProps<T extends LeaderboardEntry> {
  entries: T[]
  /** A quiet note before each time (e.g. when it was set). */
  detail?: (entry: T) => string
  /** Marks the player's own entry. */
  highlight?: (entry: T) => boolean
  /** Show only the top of the list, plus the player's own entry if it falls below. */
  limit?: number
  /** Stands in for a row's name (e.g. the player's own Anonymous, as the way to put a name on it, and then the field it is typed into). */
  renderName?: (entry: T, isMine: boolean) => React.ReactNode
  /** A small control at the end of a row, after the time. */
  renderAction?: (entry: T, isMine: boolean) => React.ReactNode
}

function LeaderboardList<T extends LeaderboardEntry>({ entries, detail, highlight, limit, renderName, renderAction }: LeaderboardListProps<T>) {
  const rows = entries.map((entry, index) => ({ entry, rank: index + 1, isMine: highlight?.(entry) ?? false }))
  let shown = rows
  if (limit !== undefined && rows.length > limit) {
    const mine = rows.slice(limit).find(row => row.isMine)
    shown = mine ? [...rows.slice(0, limit), mine] : rows.slice(0, limit)
  }

  return (
    <ol className="mt-2 space-y-0.5">
      {shown.map(({ entry, rank, isMine }, index) => (
        <React.Fragment key={`${entry.player_id}-${entry.completed_at}-${rank}`}>
          {index > 0 && rank > shown[index - 1]!.rank + 1 && (
            <li aria-hidden="true" className="px-2 text-center text-xs leading-3 text-neutral-400 dark:text-neutral-500">⋯</li>
          )}
          {/* Everything in a row is one 20px line, so the row is laid out from its top: a note under the
              name field makes the row taller without moving the rank and the time off the field's line. */}
          <li
            aria-current={isMine ? 'true' : undefined}
            className={`flex items-start gap-2.5 rounded-lg px-2 py-1.5 ${isMine ? OWN_ROW : ''}`}
          >
            <RankBadge rank={rank} />
            {renderName?.(entry, isMine) ?? (
              <span data-name className={`min-w-0 flex-1 truncate ${ROW_NAME}`}>
                {entry.display_name || 'Anonymous'}
              </span>
            )}
            {detail && <span className="shrink-0 text-[11px] leading-5 tabular-nums text-neutral-600 dark:text-neutral-300">{detail(entry)}</span>}
            <span data-time className="shrink-0 text-sm font-semibold tabular-nums text-neutral-900 dark:text-neutral-100">
              {formatTime(entry.elapsed_ms)}
            </span>
            {renderAction?.(entry, isMine)}
          </li>
        </React.Fragment>
      ))}
    </ol>
  )
}

export default LeaderboardList
