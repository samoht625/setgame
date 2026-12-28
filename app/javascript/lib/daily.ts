import { formatTime } from '../solitaire/time'
import config from '../../../config/daily.json'

export const DAILY_URL = 'https://setdaily.app/daily'
// The Puzzle is the home page.
export const PUZZLE_URL = 'https://setdaily.app/'
// The server's zone too (DailyPuzzle::TIME_ZONE).
export const DAILY_TIME_ZONE = config.time_zone

/** The Daily's calendar day (YYYY-MM-DD) at `now`. Days roll over at midnight Pacific. */
export function dailyDate(now: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: DAILY_TIME_ZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).formatToParts(now)
  const part = (type: Intl.DateTimeFormatPartTypes) => parts.find(p => p.type === type)?.value
  return `${part('year')}-${part('month')}-${part('day')}`
}

const DAY_LABEL = new Intl.DateTimeFormat('en-US', { timeZone: DAILY_TIME_ZONE, month: 'short', day: 'numeric' })

/**
 * The day a moment fell on by the dailies' clock, as "Nov 15": the day the
 * server counts it under, wherever the reader is.
 */
export function dailyDayLabel(at: Date): string {
  return DAY_LABEL.format(at)
}

/**
 * A day closes this long after it ends at midnight Pacific: 12:15 AM. The
 * number is the server's (DailyPuzzle::RESULTS_CUTOFF reads the same file).
 */
export const RESULTS_CUTOFF_MS = config.results_cutoff_minutes * 60_000

/**
 * Whether the day `date` (YYYY-MM-DD) has closed: it is 12:15 AM Pacific or
 * later on the day after. From then the server ranks nothing more on it, its
 * results are final and emailed, and its archive page is there.
 */
export function dayClosed(date: string, now: Date = new Date()): boolean {
  return date < dailyDate(new Date(now.getTime() - RESULTS_CUTOFF_MS))
}

/** What the server answers when a run started before midnight is finished after its day closed. */
export const DAY_CLOSED_ERROR = 'day_closed'
export const LATE_RUN_NOTE = 'Finished after 12:15 AM PT, when the day’s results were final, so this run isn’t ranked.'
export const LATE_RUN_TOAST = 'Finished after 12:15 AM PT, so it isn’t ranked'

/**
 * Whether a daily's day `number` has its page in the archive (/daily/:number,
 * /puzzle/:number), given today's number: every day before today, bar
 * yesterday until it closes.
 */
export function archivedNumber(number: number, todayNumber: number, now: Date = new Date()): boolean {
  const yesterdayClosed = dailyDate(new Date(now.getTime() - RESULTS_CUTOFF_MS)) === dailyDate(now)
  return Number.isInteger(number) && number >= 1 && number < todayNumber - (yesterdayClosed ? 0 : 1)
}

export type DailyShare = {
  number: number
  elapsedMs: number
  // Signed by the server; lets link previews show this result.
  token?: string
  rank?: number
  total?: number
  streak?: number
  /** g/y/r per set found (Daily Deal) or h/m per attempt (Puzzle). */
  marks?: string
}

export type ShareLink = { title: string; text: string; url: string }

const MARK_EMOJI: Record<string, string> = { g: '🟩', y: '🟨', r: '🟥', h: '✅', m: '❌' }

/** The spoiler-free grid, nine squares to a row. */
export function shareGrid(marks: string | undefined): string {
  const squares = Array.from(marks ?? '').map(mark => MARK_EMOJI[mark]).filter(Boolean)
  const rows: string[] = []
  for (let i = 0; i < squares.length; i += 9) rows.push(squares.slice(i, i + 9).join(''))
  return rows.join('\n')
}

/** "🏆 2nd of 5 · 🔥 3 days"; the streak only from two days up. */
export function shareStanding({ rank, total, streak }: DailyShare): string {
  const parts: string[] = []
  if (rank && total && rank <= total) parts.push(`🏆 ${ordinal(rank)} of ${total}`)
  if (streak && streak >= 2) parts.push(`🔥 ${streak} days`)
  return parts.join(' · ')
}

function resultLink(name: string, base: string, result: DailyShare): ShareLink {
  const title = `${name} #${result.number}`
  return {
    title,
    text: [`${title} · ${formatTime(result.elapsedMs)}`, shareGrid(result.marks), shareStanding(result)].filter(Boolean).join('\n'),
    url: result.token ? `${base}?r=${encodeURIComponent(result.token)}` : base
  }
}

/** What the share sheet gets. The link is its own field so Messages can unfurl it into a preview. */
export function dailyShareLink(result: DailyShare): ShareLink {
  return resultLink('Set Daily Deal', DAILY_URL, result)
}

export function puzzleShareLink(result: DailyShare): ShareLink {
  return resultLink('Set Puzzle', PUZZLE_URL, result)
}

/** The share of a day's finishers a rank is within (17 for the top 17%), or null when there is nobody to be ahead of. */
export function topPercent(rank: number, total: number, percentile?: number): number | null {
  if (total <= 1) return null
  return percentile ?? Math.min(100, Math.max(1, Math.ceil((rank * 100) / total)))
}

export function formatRankSummary(rank: number, total: number, percentile?: number): string {
  const pct = topPercent(rank, total, percentile)
  return pct === null ? `#${rank} of ${total}` : `#${rank} of ${total}, top ${pct}%`
}

/** A closed day's final result, as its archive page shares it. */
export type FinalRankShare = {
  kind: 'daily' | 'puzzle'
  number: number
  elapsedMs: number
  rank: number
  total: number
  percentile?: number
  medianMs: number | null
  bestMs: number | null
  streak?: number
  marks?: string
  token?: string
}

export function finalRankShareLink(result: FinalRankShare): ShareLink {
  const name = result.kind === 'puzzle' ? 'Set Puzzle' : 'Set Daily Deal'
  const base = result.kind === 'puzzle' ? PUZZLE_URL : DAILY_URL
  const title = `${name} #${result.number}`
  const standingParts = [`🏆 ${formatRankSummary(result.rank, result.total, result.percentile)}`]
  if (result.streak && result.streak >= 2) standingParts.push(`🔥 ${result.streak} days`)
  const compareParts: string[] = []
  if (result.medianMs !== null) compareParts.push(`Median ${formatTime(result.medianMs)}`)
  if (result.bestMs !== null) compareParts.push(`Best ${formatTime(result.bestMs)}`)
  return {
    title,
    text: [
      `${title} · ${formatTime(result.elapsedMs)}`,
      standingParts.join(' · '),
      compareParts.join(' · '),
      shareGrid(result.marks)
    ].filter(Boolean).join('\n'),
    url: result.token ? `${base}?r=${encodeURIComponent(result.token)}` : base
  }
}

const ORDINAL_SUFFIXES: Partial<Record<Intl.LDMLPluralRule, string>> = { one: 'st', two: 'nd', few: 'rd' }
const ordinalRules = new Intl.PluralRules('en-US', { type: 'ordinal' })

export function ordinal(n: number): string {
  return `${n}${ORDINAL_SUFFIXES[ordinalRules.select(n)] ?? 'th'}`
}

/** "7h 5m" / "42m", rounded up so it never reads 0m before the rollover. */
export function formatCountdown(ms: number): string {
  const minutes = Math.max(1, Math.ceil(ms / 60_000))
  const hours = Math.floor(minutes / 60)
  return hours > 0 ? `${hours}h ${minutes % 60}m` : `${minutes}m`
}

export type ShareOutcome = 'shared' | 'copied' | 'cancelled' | 'failed'

/** The native share sheet on touch devices; elsewhere the text and link go to the clipboard together. */
export async function shareLink(link: ShareLink): Promise<ShareOutcome> {
  const touch = typeof window.matchMedia === 'function' && window.matchMedia('(pointer: coarse)').matches
  if (touch && typeof navigator.share === 'function') {
    try {
      // Text and link go in one field. With a separate `url`, iOS share
      // targets like Messages keep only the link preview and drop the text;
      // a link at the end of the text still unfurls into a preview.
      await navigator.share({ text: shareText(link) })
      return 'shared'
    } catch (error) {
      if (error instanceof DOMException && error.name === 'AbortError') return 'cancelled'
    }
  }
  return (await copyText(shareText(link))) ? 'copied' : 'failed'
}

export function shareText(link: ShareLink): string {
  return `${link.text}\n${link.url}`
}

async function copyText(text: string): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text)
    return true
  } catch {
    // No async clipboard (older browsers, insecure origins): copy a selection instead.
  }
  try {
    const field = document.createElement('textarea')
    field.value = text
    field.setAttribute('readonly', '')
    field.style.position = 'fixed'
    field.style.opacity = '0'
    document.body.appendChild(field)
    field.select()
    const copied = document.execCommand('copy')
    field.remove()
    return copied
  } catch {
    return false
  }
}
