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
 * delegated time-distribution popover (initDifficultyPopovers). The same
 * markup as archive_difficulty_badge (ArchiveHelper) writes for the archive.
 */
const DifficultyBadge: React.FC<DifficultyBadgeProps> = ({ stats, kind }) => {
  if (!stats.difficulty) return null

  const { label } = difficultyMeta(stats.difficulty)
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
      className="difficulty-pill"
    >
      <span aria-hidden="true" className="difficulty-meter" data-level={stats.difficulty} />
      <span className="text-trim-caps">{label}</span>
    </button>
  )
}

export default DifficultyBadge
