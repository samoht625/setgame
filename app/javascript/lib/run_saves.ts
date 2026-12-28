export type DailyKind = 'daily' | 'puzzle'

/** Where this browser keeps today's ranked run of each daily game. */
export const RUN_SAVE_KEYS: Record<DailyKind, string> = { daily: 'setgame_daily_v1', puzzle: 'setgame_puzzle_v1' }
