import React from 'react'
import { difficultyMeta } from '../lib/difficulty_popover'
import type { DayTimeStats } from '../lib/solo_api'
import { formatTime } from '../solitaire/time'

interface DifficultyBadgeProps {
  stats: DayTimeStats
  kind: 'daily' | 'puzzle'
}

/**
 * Easy / Medium / Hard difficulty pill. Hover, focus, or tap reveals the
 * delegated time-distribution popover (initDifficultyPopovers).
 */
const DifficultyBadge: React.FC<DifficultyBadgeProps> = ({ stats, kind }) => {
  if (!stats.difficulty) return null

  const { label, badgeClass } = difficultyMeta(stats.difficulty)
  const parts = [
    label,
    `Best ${formatTime(stats.best_ms)}`,
    `Median ${formatTime(stats.median_ms)}`,
    stats.p25_ms !== null && stats.p75_ms !== null ? `Q1–Q3 ${formatTime(stats.p25_ms)}–${formatTime(stats.p75_ms)}` : null,
    `${stats.count} ${stats.count === 1 ? 'finisher' : 'finishers'}`
  ].filter(Boolean)
  const summary = parts.join(' · ')

  return (
    <button
      type="button"
      data-difficulty-badge={stats.difficulty}
      data-kind={kind}
      data-count={stats.count}
      data-best-ms={stats.best_ms}
      data-median-ms={stats.median_ms}
      data-p25-ms={stats.p25_ms ?? undefined}
      data-p75-ms={stats.p75_ms ?? undefined}
      aria-label={`${label} difficulty. ${summary}`}
      aria-expanded={false}
      title={summary}
      className={`inline-flex cursor-help items-center rounded-full px-1.5 py-px text-[10px] font-semibold leading-4 tracking-wide ring-1 ring-inset transition-opacity hover:opacity-90 focus:outline-none focus-visible:ring-2 focus-visible:ring-neutral-400 ${badgeClass}`}
    >
      {label}
    </button>
  )
}

export default DifficultyBadge
