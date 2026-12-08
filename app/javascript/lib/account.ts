import { headers, apiFetch } from './solo_api'
import { switchPlayer } from './player_id'
import { browserTimeZone } from './reminder'
import { showToast, toastAfterReload } from './toast'

export type SignInRequest = 'sent' | 'invalid_email' | 'rate_limited' | 'failed'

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

/** Signs this browser out; it continues as a new anonymous player. */
export async function signOut(): Promise<boolean> {
  try {
    const res = await apiFetch('/api/sign_in', { method: 'DELETE', headers: headers(), credentials: 'same-origin' })
    if (!res.ok) throw new Error(`sign out: ${res.status}`)
    const data = await res.json()
    switchPlayer(data.player_id, data.player_key, { forgetRuns: 'all' })
    toastAfterReload('Signed out')
    window.location.reload()
    return true
  } catch {
    showToast('Couldn’t sign out. Try again.')
    return false
  }
}

export const EMAIL_PATTERN = /^[^@\s]+@[^@\s]+\.[^@\s]+$/
