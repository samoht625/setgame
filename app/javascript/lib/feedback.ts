import { apiFetch, headers } from './solo_api'

export type FeedbackMode = 'puzzle' | 'daily' | 'solo' | 'multiplayer' | 'stats' | 'archive' | 'blog'
export type FeedbackSource = 'menu' | 'result'
export type FeedbackError = 'empty' | 'message_too_short' | 'message_too_long' | 'contact_too_long' | 'rate_limited' | 'failed'

export const MIN_FEEDBACK_LENGTH = 3
export const MAX_FEEDBACK_LENGTH = 2000
export const MAX_CONTACT_LENGTH = 254

export const FEEDBACK_ERRORS: Record<FeedbackError, string> = {
  empty: 'Write a note before sending.',
  message_too_short: `Please write at least ${MIN_FEEDBACK_LENGTH} characters.`,
  message_too_long: `Please keep your note under ${MAX_FEEDBACK_LENGTH.toLocaleString()} characters.`,
  contact_too_long: 'Contact info is too long.',
  rate_limited: 'You’ve sent a few notes recently. Try again in a few minutes.',
  failed: 'Couldn’t send your feedback. Try again.'
}

export function feedbackModeFromPath(pathname: string): FeedbackMode | null {
  const path = pathname.replace(/\/+$/, '') || '/'
  if (path === '/' || path === '/puzzle') return 'puzzle'
  if (path === '/daily') return 'daily'
  if (path === '/practice') return 'solo'
  if (path === '/m' || path.startsWith('/m/')) return 'multiplayer'
  if (path === '/stats') return 'stats'
  if (path === '/archive' || /^\/(daily|puzzle)\/\d+$/.test(path)) return 'archive'
  if (path === '/blog' || path.startsWith('/blog/')) return 'blog'
  return null
}

export type SubmitFeedbackPayload = {
  message: string
  contact?: string
  website?: string
  path: string
  mode: FeedbackMode | null
}

export async function submitFeedback(payload: SubmitFeedbackPayload): Promise<'sent' | FeedbackError> {
  try {
    const res = await apiFetch('/api/feedback', {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify({
        message: payload.message,
        contact: payload.contact ?? '',
        website: payload.website ?? '',
        path: payload.path,
        mode: payload.mode
      }),
      signal: AbortSignal.timeout(15000)
    })
    if (res.ok) return 'sent'
    if (res.status === 429) return 'rate_limited'
    if (res.status === 422) {
      try {
        const data = (await res.json()) as { error?: string }
        if (data.error === 'message_too_short') return 'message_too_short'
        if (data.error === 'message_too_long') return 'message_too_long'
        if (data.error === 'contact_too_long') return 'contact_too_long'
      } catch {
        // Fall through to generic failure message.
      }
    }
    return 'failed'
  } catch {
    return 'failed'
  }
}
