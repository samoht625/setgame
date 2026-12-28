import { withTimeout } from './abort'
import { adoptServerPlayer, getPlayerId, getPlayerKey, isNewPlayer } from './player_id'
import { getSavedName } from './player_name'
import { rememberStatus } from './boot'
import { markFirstTouchRecorded, unrecordedFirstTouch } from './source'

export function headers(json = true): HeadersInit {
  const h: Record<string, string> = {
    Accept: 'application/json',
    'X-Player-Id': getPlayerId()
  }
  // Player ids are public; the key proves this browser owns its id.
  const key = getPlayerKey()
  if (key) h['X-Player-Key'] = key
  // Lets the server keep an existing player over an id this page just made up.
  if (isNewPlayer()) h['X-Player-New'] = '1'
  const touch = unrecordedFirstTouch()
  if (touch) {
    h['X-Player-Source'] = touch.source
    h['X-Player-Landing'] = touch.landing
  }
  if (json) h['Content-Type'] = 'application/json'
  return h
}

const GAME_STARTS = new Set(['/api/solo/games', '/api/daily/games', '/api/puzzle/games'])

/** fetch for the game API: adopts the player (and key) the server says it used. */
export async function apiFetch(input: string, init: RequestInit): Promise<Response> {
  const res = await fetch(input, init)
  adoptServerPlayer(res.headers.get('X-Player-Id'), res.headers.get('X-Player-Key'))
  if (res.ok && GAME_STARTS.has(input)) markFirstTouchRecorded()
  return res
}

export type SoloGameStart = {
  game_id: string
  seed: number
  rules_version: number
}

export type LeaderboardEntry = {
  player_id: string
  display_name: string | null
  elapsed_ms: number
  completed_at: string
}

export type ClaimEvent = {
  type: 'claim'
  cards: number[]
  t_ms: number
}

/** `replay`: the run's claim timing is on record, so it can be compared. */
export type DailyEntry = LeaderboardEntry & { misses: number | null; replay?: boolean }

export type DailyReplayRun = {
  display_name: string | null
  elapsed_ms: number
  rank: number
  claims: Array<{ cards: number[]; t_ms: number }>
}

export type DailyComparison = {
  date: string
  number: number
  seed: number
  me: DailyReplayRun
  them: DailyReplayRun
}

export type DayDifficulty = 'easy' | 'medium' | 'hard'

export type DayTimeStats = {
  count: number
  best_ms: number
  median_ms: number
  p25_ms: number | null
  p75_ms: number | null
  difficulty: DayDifficulty | null
}

export type YesterdayStanding = {
  kind: 'daily' | 'puzzle'
  date: string
  number: number
  elapsed_ms: number
  rank: number
  total: number
  percentile: number
  median_ms: number | null
  best_ms: number | null
  p25_ms?: number | null
  p75_ms?: number | null
  streak: number
  marks: string
  share_token: string
}

export type DailyStatus = {
  date: string
  number: number
  next_at: string
  total: number
  stats?: DayTimeStats | null
  leaderboard: DailyEntry[]
  me: {
    attempted: boolean
    /** The Daily Deal's unfinished try can be picked up again. */
    resumable?: boolean
    streak: number
    result: {
      display_name?: string | null
      elapsed_ms: number
      misses: number | null
      rank: number
      total: number
      share_token: string
      replay?: boolean
      /** The share grid: g/y/r per set (Daily Deal) or h/m per attempt (Puzzle). */
      marks?: string
      streak?: number
    } | null
    yesterday?: YesterdayStanding | null
  }
}

export type DailyStart = {
  date: string
  number: number
  next_at: string
  seed: number
  rules_version: number
  game_id: string
  started_at?: string
  resumed?: boolean
  events?: ClaimEvent[]
}

export async function startSoloGame(parentSignal?: AbortSignal): Promise<SoloGameStart | null> {
  const { signal, cleanup } = withTimeout(8000, parentSignal)
  try {
    const res = await apiFetch('/api/solo/games', {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      signal
    })
    if (!res.ok) return null
    return (await res.json()) as SoloGameStart
  } catch {
    return null
  } finally {
    cleanup()
  }
}

export async function submitSoloScore(body: {
  game_id: string
  elapsed_ms: number
  events: ClaimEvent[]
  misses?: number
  display_name?: string | null
}): Promise<{ ok: true; score?: LeaderboardEntry; previousBestMs?: number | null } | { ok: false; error: string; retryable: boolean }> {
  try {
    const res = await apiFetch('/api/solo/scores', {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(10000)
    })
    const data = await res.json()
    // The server checks ownership before reporting an already accepted game.
    if (res.status === 422 && data.error === 'already_completed') return { ok: true }
    if (!res.ok) return { ok: false, error: data.error || 'submit_failed', retryable: res.status >= 500 || res.status === 429 }
    return { ok: true, score: data.score, previousBestMs: data.previous_best_ms }
  } catch {
    return { ok: false, error: 'network_error', retryable: true }
  }
}

/** Sync unfinished games every few sets as well as on quit, so a killed tab loses little. */
export const PROGRESS_SYNC_EVERY = 3

/** Fire-and-forget: records how far an unfinished game got, with its claims. Safe to call while the page is unloading. */
export function reportSoloProgress(gameId: string, events: ClaimEvent[]): void {
  try {
    apiFetch(`/api/solo/games/${encodeURIComponent(gameId)}/progress`, {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify({ sets_found: events.length, events }),
      keepalive: true
    }).catch(() => {})
  } catch {
    // Progress is best-effort analytics.
  }
}

export async function fetchLeaderboard(
  period: 'daily' | 'weekly' | 'monthly',
  limit = 20,
  signal?: AbortSignal
): Promise<LeaderboardEntry[]> {
  const res = await apiFetch(`/api/solo/leaderboard?period=${period}&limit=${limit}`, {
    headers: headers(false),
    credentials: 'same-origin',
    signal
  })
  if (!res.ok) throw new Error('Could not load leaderboard')
  const data = await res.json()
  return data.entries || []
}

export async function fetchPersonalBests(signal?: AbortSignal): Promise<Record<string, LeaderboardEntry | null>> {
  const res = await apiFetch('/api/solo/personal_bests', {
    headers: headers(false),
    credentials: 'same-origin',
    signal
  })
  if (!res.ok) throw new Error('Could not load personal bests')
  return await res.json()
}

export async function fetchDailyStatus(signal?: AbortSignal): Promise<DailyStatus> {
  const res = await apiFetch('/api/daily', {
    headers: headers(false),
    credentials: 'same-origin',
    signal
  })
  if (!res.ok) throw new Error('Could not load the daily')
  return rememberStatus('daily', await res.json())
}

/** Whether this player is done with today's Daily Deal or Puzzle. */
export async function fetchDailyDone(kind: 'daily' | 'puzzle', signal?: AbortSignal): Promise<boolean> {
  const res = await apiFetch(`/api/${kind}/done`, { headers: headers(false), credentials: 'same-origin', signal })
  if (!res.ok) throw new Error('Could not load the daily')
  return Boolean((await res.json()).done)
}

/** The player's finished run and another finisher's from the same day, claim by claim. */
export async function fetchDailyComparison(date: string, playerId: string, parentSignal?: AbortSignal): Promise<DailyComparison> {
  const { signal, cleanup } = withTimeout(10000, parentSignal)
  try {
    const query = new URLSearchParams({ date, player_id: playerId })
    const res = await apiFetch(`/api/daily/compare?${query}`, {
      headers: headers(false),
      credentials: 'same-origin',
      signal
    })
    if (!res.ok) throw new Error('Could not load the replay')
    return await res.json()
  } finally {
    cleanup()
  }
}

/** Deals today's one try, hands back an unfinished one, or says it's already been used. */
export async function startDailyGame(): Promise<DailyStart | 'already_played' | null> {
  try {
    const res = await apiFetch('/api/daily/games', {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      signal: AbortSignal.timeout(8000)
    })
    if (res.status === 409) return 'already_played'
    if (!res.ok) return null
    return (await res.json()) as DailyStart
  } catch {
    return null
  }
}

export function getPlayerDisplayName(): string | null {
  return getSavedName()
}

/** Puts a name on the player's own score for today; the game id proves it's theirs. */
export async function nameDailyScore(gameId: string, displayName: string): Promise<boolean> {
  try {
    const res = await apiFetch('/api/daily/name', {
      method: 'PATCH',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify({ game_id: gameId, display_name: displayName }),
      signal: AbortSignal.timeout(8000)
    })
    return res.ok
  } catch {
    return false
  }
}
