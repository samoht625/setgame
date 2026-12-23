import { apiFetch, headers } from './solo_api'
import { signedInEmail } from './player_id'

const CHANGE_EVENT = 'setgame:reminder'
const SYNC_STORAGE_KEY = 'setgame_reminder_sync'
export const DEFAULT_REMINDER_MINUTES = 480
/** Half-hourly, minutes after local midnight. Must match Reminder::TIMES. */
export const REMINDER_TIMES = Array.from({ length: 48 }, (_, i) => i * 30)

let requestSeq = 0
let syncSubscribers = 0
let stopGlobalSync: (() => void) | null = null

export function reminderLabel(minutes: number): string {
  const hour = Math.floor(minutes / 60)
  return `${((hour + 11) % 12) + 1}:${String(minutes % 60).padStart(2, '0')} ${hour < 12 ? 'AM' : 'PM'}`
}

export function browserTimeZone(): string | undefined {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone
  } catch {
    return undefined
  }
}

export type ReminderSetting = { enabled: boolean; minutes: number }

/** The signed-in account's reminder, from the page (see HomeController); null when signed out. */
export function getReminder(): ReminderSetting | null {
  const content = document.querySelector<HTMLMetaElement>('meta[name="setgame-reminder"]')?.content
  if (content === undefined) return null
  // "480" when on, "off:480" when off (keeping the last time chosen).
  const enabled = !content.startsWith('off')
  const minutes = Number(content.replace(/^off:?/, ''))
  return { enabled, minutes: REMINDER_TIMES.includes(minutes) && content !== 'off' ? minutes : DEFAULT_REMINDER_MINUTES }
}

function remember(setting: ReminderSetting, { broadcast = true }: { broadcast?: boolean } = {}): void {
  const meta = document.querySelector<HTMLMetaElement>('meta[name="setgame-reminder"]')
  if (meta) meta.content = setting.enabled ? String(setting.minutes) : `off:${setting.minutes}`
  window.dispatchEvent(new CustomEvent<ReminderSetting>(CHANGE_EVENT, { detail: setting }))
  if (!broadcast) return
  try {
    localStorage.setItem(SYNC_STORAGE_KEY, JSON.stringify({ enabled: setting.enabled, minutes: setting.minutes, at: Date.now() }))
  } catch {
    // Cross-tab sync is best-effort.
  }
}

export function onReminderChange(listener: (setting: ReminderSetting) => void): () => void {
  const handler = (event: Event) => listener((event as CustomEvent<ReminderSetting>).detail)
  window.addEventListener(CHANGE_EVENT, handler)
  return () => window.removeEventListener(CHANGE_EVENT, handler)
}

/** Fetches the signed-in account's live preference from the server so open tabs never go stale. */
export async function refreshReminder(): Promise<ReminderSetting | null> {
  if (!signedInEmail()) return null
  const seq = ++requestSeq
  try {
    const res = await apiFetch('/api/reminder', {
      method: 'GET',
      headers: headers(false),
      credentials: 'same-origin',
      cache: 'no-store',
      signal: AbortSignal.timeout(8000)
    })
    if (!res.ok) return null
    const data = await res.json()
    const minutes = Number(data.minutes)
    const next: ReminderSetting = {
      enabled: Boolean(data.enabled),
      minutes: REMINDER_TIMES.includes(minutes) ? minutes : DEFAULT_REMINDER_MINUTES
    }
    if (seq === requestSeq) remember(next, { broadcast: false })
    return next
  } catch {
    return null
  }
}

/** Keeps the cached preference in sync across tabs, email unsubscribes, and bfcache restores. */
export function subscribeReminderSync(): () => void {
  if (typeof window === 'undefined' || !signedInEmail()) return () => {}
  syncSubscribers += 1
  if (syncSubscribers === 1) {
    const onVisibility = () => {
      if (document.visibilityState === 'visible') void refreshReminder()
    }
    const onPageShow = (event: PageTransitionEvent) => {
      if (event.persisted) void refreshReminder()
    }
    const onStorage = (event: StorageEvent) => {
      if (event.key !== SYNC_STORAGE_KEY || !event.newValue) return
      try {
        const data = JSON.parse(event.newValue) as { enabled?: unknown; minutes?: unknown }
        if (typeof data.enabled !== 'boolean') return
        const minutes = Number(data.minutes)
        remember({
          enabled: data.enabled,
          minutes: REMINDER_TIMES.includes(minutes) ? minutes : DEFAULT_REMINDER_MINUTES
        }, { broadcast: false })
      } catch {
        // Ignore malformed storage entries.
      }
    }
    document.addEventListener('visibilitychange', onVisibility)
    window.addEventListener('pageshow', onPageShow)
    window.addEventListener('storage', onStorage)
    stopGlobalSync = () => {
      document.removeEventListener('visibilitychange', onVisibility)
      window.removeEventListener('pageshow', onPageShow)
      window.removeEventListener('storage', onStorage)
    }
  }
  return () => {
    syncSubscribers = Math.max(0, syncSubscribers - 1)
    if (syncSubscribers === 0 && stopGlobalSync) {
      stopGlobalSync()
      stopGlobalSync = null
    }
  }
}

export async function saveReminder(setting: ReminderSetting): Promise<boolean> {
  const seq = ++requestSeq
  try {
    const res = await apiFetch('/api/reminder', {
      method: 'PATCH',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify({ enabled: setting.enabled, minutes: setting.minutes, time_zone: browserTimeZone() }),
      signal: AbortSignal.timeout(8000)
    })
    if (!res.ok) return false
    const data = await res.json()
    const next: ReminderSetting = { enabled: Boolean(data.enabled), minutes: Number(data.minutes) }
    if (seq === requestSeq) remember(next)
    return true
  } catch {
    return false
  }
}
