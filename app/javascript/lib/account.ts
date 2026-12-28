import { headers, apiFetch } from './solo_api'
import { switchPlayer } from './player_id'
import { browserTimeZone } from './reminder'
import { showToast, toastAfterReload } from './toast'

export type SignInRequest = 'sent' | 'invalid_email' | 'rate_limited' | 'failed'
export type SignInError = Exclude<SignInRequest, 'sent'> | 'empty'

/** What the email field says when a link couldn't be sent, wherever it is asked for. */
export const SIGN_IN_ERRORS: Record<SignInError, string> = {
  empty: 'Enter your email.',
  invalid_email: 'That doesn’t look like an email.',
  rate_limited: 'Too many tries. Try again in a few minutes.',
  failed: 'Couldn’t send the email. Try again.'
}

export type SignInRequestOptions = {
  resultsEmail?: boolean
  captureSource?: 'finish' | 'menu' | 'expired'
  captureKind?: 'daily' | 'puzzle'
}

/** Emails a one-tap sign-in / confirm link. The answer never says whether the email has an account. */
export async function requestSignIn(email: string, options: SignInRequestOptions = {}): Promise<SignInRequest> {
  try {
    const res = await apiFetch('/api/sign_in', {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify({
        email,
        return_to: window.location.pathname,
        time_zone: browserTimeZone(),
        results_email: options.resultsEmail ?? false,
        capture_source: options.captureSource,
        capture_kind: options.captureKind
      }),
      signal: AbortSignal.timeout(15000)
    })
    if (res.ok) return 'sent'
    if (res.status === 422) return 'invalid_email'
    if (res.status === 429) return 'rate_limited'
    return 'failed'
  } catch {
    return 'failed'
  }
}

/** Records that the finish-screen email capture prompt was shown (idempotent per player/day/mode). */
export function recordEmailCapturePrompt(kind: 'daily' | 'puzzle', day?: string): void {
  try {
    apiFetch('/api/email_capture/prompt', {
      method: 'POST',
      headers: headers(),
      credentials: 'same-origin',
      body: JSON.stringify({ kind, day }),
      keepalive: true
    }).catch(() => {})
  } catch {
    // Best-effort funnel metric.
  }
}

const PENDING_KEY = 'setgame_results_email_pending'
// Must match SignInToken::LIFETIME: after it the emailed link no longer works.
const PENDING_MS = 30 * 60_000

/**
 * The address a results-email confirm link was sent to from this tab and
 * hasn't been confirmed here yet, while that link still works. Both games'
 * result cards read it, so the second one doesn't ask again.
 */
export function pendingResultsEmail(now: number = Date.now()): string | null {
  try {
    const saved = JSON.parse(sessionStorage.getItem(PENDING_KEY) || 'null') as { email?: unknown; at?: unknown } | null
    if (typeof saved?.email !== 'string' || typeof saved.at !== 'number') return null
    return now - saved.at < PENDING_MS && EMAIL_PATTERN.test(saved.email) ? saved.email : null
  } catch {
    return null
  }
}

/** Remembers where the confirm link went; null forgets it. */
export function rememberPendingResultsEmail(email: string | null, now: number = Date.now()): void {
  try {
    if (email) sessionStorage.setItem(PENDING_KEY, JSON.stringify({ email, at: now }))
    else sessionStorage.removeItem(PENDING_KEY)
  } catch {
    // Without storage the card asks again after a reload.
  }
}

/** Signs this browser out; it continues as a new anonymous player. */
export async function signOut(everywhere = false): Promise<boolean> {
  try {
    const res = await apiFetch(everywhere ? '/api/sign_in?everywhere=1' : '/api/sign_in', { method: 'DELETE', headers: headers(), credentials: 'same-origin' })
    if (!res.ok) throw new Error(`sign out: ${res.status}`)
    const data = await res.json()
    switchPlayer(data.player_id, data.player_key, { forgetRuns: 'all' })
    toastAfterReload(everywhere ? 'Signed out on every device' : 'Signed out')
    window.location.reload()
    return true
  } catch {
    showToast('Couldn’t sign out. Try again.')
    return false
  }
}

export const EMAIL_PATTERN = /^[^@\s,;:<>()"\[\]\\]+@[^@\s,;:<>()"\[\]\\]+\.[^@\s,;:<>()"\[\]\\]+$/
