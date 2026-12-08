import React, { useEffect, useId, useRef, useState } from 'react'
import {
  EMAIL_PATTERN,
  pendingResultsEmail,
  recordEmailCapturePrompt,
  rememberPendingResultsEmail,
  requestSignIn,
  SIGN_IN_ERRORS,
  type SignInError
} from '../lib/account'
import { track } from '../lib/analytics'
import { primaryButton } from '../lib/buttons'
import { signedInEmail, signInEnabled } from '../lib/player_id'
import { DEFAULT_REMINDER_MINUTES, saveReminder } from '../lib/reminder'
import { useReminder } from '../hooks/useReminder'
import ResendLine from '../components/ResendLine'

const RESEND_SECONDS = 30

// The line's resting states are one height, so turning the email on doesn't move what's under it.
const SLOT = 'mt-1 flex min-h-9 flex-wrap items-center justify-center gap-x-1'
const chip = 'inline-flex min-h-9 cursor-pointer items-center gap-1.5 rounded-full bg-neutral-100 px-3.5 text-xs font-medium text-neutral-800 transition-colors hover:bg-neutral-200 disabled:cursor-default disabled:opacity-60 dark:bg-neutral-800 dark:text-neutral-100 dark:hover:bg-neutral-700'
const quiet = 'inline-flex min-h-9 cursor-pointer items-center rounded-full px-3 text-xs font-medium text-neutral-600 transition-colors hover:bg-neutral-100 hover:text-neutral-900 disabled:cursor-default disabled:opacity-60 dark:text-neutral-300 dark:hover:bg-neutral-800 dark:hover:text-neutral-100'
const alert = 'text-xs text-rose-700 dark:text-rose-300'

const ignore = { 'data-1p-ignore': true, 'data-lpignore': 'true', 'data-bwignore': 'true', 'data-form-type': 'other' } as const

interface ResultsEmailLineProps {
  kind: 'daily' | 'puzzle'
  /** The day the result is for (YYYY-MM-DD). */
  day?: string
}

/**
 * Under the live rank on today's result card: where the final rank will be
 * said. Someone who already gets the 12:15 AM PT results email is told it's
 * coming; anyone else is offered it, in one tap with an account and with
 * one email field without. Nothing shows when the site can't send email.
 */
const ResultsEmailLine: React.FC<ResultsEmailLineProps> = ({ kind, day }) => {
  if (signedInEmail()) return <AccountLine kind={kind} />
  if (!signInEnabled()) return null
  return <EmailCapture kind={kind} day={day} />
}

/** Signed in: the email is a setting, so it's said when on and one tap when off. */
const AccountLine: React.FC<{ kind: 'daily' | 'puzzle' }> = ({ kind }) => {
  const reminder = useReminder()
  const [saving, setSaving] = useState(false)
  const [failed, setFailed] = useState(false)
  // Turned on from this card: the tap can be taken back where it was made.
  const [turnedOnHere, setTurnedOnHere] = useState(false)

  const set = async (enabled: boolean) => {
    setSaving(true)
    setFailed(false)
    const ok = await saveReminder({ enabled, minutes: reminder?.minutes ?? DEFAULT_REMINDER_MINUTES })
    setSaving(false)
    setFailed(!ok)
    if (ok) setTurnedOnHere(enabled)
    track('results_email_prompt', { action: enabled ? 'turned_on' : 'undone', kind, ok })
  }

  return (
    <div data-results-email={reminder?.enabled ? 'on' : 'off'}>
      <div className={SLOT}>
        {reminder?.enabled ? (
          <>
            <p role={turnedOnHere ? 'status' : undefined} className="flex items-center gap-1.5 text-xs text-neutral-500 dark:text-neutral-400">
              <CheckIcon />
              We’ll email where you land at 12:15 AM PT
            </p>
            {turnedOnHere && (
              <button type="button" disabled={saving} onClick={() => void set(false)} className={quiet}>
                Undo
              </button>
            )}
          </>
        ) : (
          <button type="button" disabled={saving} onClick={() => void set(true)} aria-label="See where you land: email me my final rank at 12:15 AM PT" className={chip}>
            <MailIcon />
            <InviteLabel />
          </button>
        )}
      </div>
      {failed && <p role="alert" className={alert}>Couldn’t save. Try again.</p>}
    </div>
  )
}

/** Signed out: an invitation that opens one email field, then says to check the inbox. */
const EmailCapture: React.FC<ResultsEmailLineProps> = ({ kind, day }) => {
  const [email, setEmail] = useState(() => pendingResultsEmail() ?? '')
  const [step, setStep] = useState<'invite' | 'form' | 'sent'>(() => (pendingResultsEmail() ? 'sent' : 'invite'))
  const [sending, setSending] = useState(false)
  const [error, setError] = useState<SignInError | null>(null)
  const [cooldown, setCooldown] = useState(0)
  const reportedKeyRef = useRef<string | null>(null)
  const inviteRef = useRef<HTMLButtonElement | null>(null)
  const inputRef = useRef<HTMLInputElement | null>(null)
  // Where focus goes after the step changes on a tap; a card that just appeared takes none.
  const focusRef = useRef<'invite' | 'input' | null>(null)
  const hintId = useId()
  const errorId = useId()

  useEffect(() => {
    const key = `${kind}:${day ?? ''}`
    if (reportedKeyRef.current === key) return
    reportedKeyRef.current = key
    recordEmailCapturePrompt(kind, day)
    track('results_email_prompt', { action: 'shown', kind })
  }, [kind, day])

  useEffect(() => {
    if (cooldown <= 0) return
    const timer = setTimeout(() => setCooldown(value => value - 1), 1000)
    return () => clearTimeout(timer)
  }, [cooldown])

  useEffect(() => {
    const target = focusRef.current
    focusRef.current = null
    if (target === 'input') inputRef.current?.focus()
    else if (target === 'invite') inviteRef.current?.focus()
  }, [step])

  const open = () => {
    focusRef.current = 'input'
    setStep('form')
    track('results_email_prompt', { action: 'opened', kind })
  }

  const close = () => {
    focusRef.current = 'invite'
    setError(null)
    setStep('invite')
    track('results_email_prompt', { action: 'dismissed', kind })
  }

  const changeEmail = () => {
    rememberPendingResultsEmail(null)
    focusRef.current = 'input'
    setError(null)
    setStep('form')
  }

  const send = async (resend = false): Promise<boolean> => {
    const value = email.trim()
    if (value === '' || !EMAIL_PATTERN.test(value)) {
      setError(value === '' ? 'empty' : 'invalid_email')
      inputRef.current?.focus()
      return false
    }
    setSending(true)
    setError(null)
    const outcome = await requestSignIn(value, {
      resultsEmail: true,
      captureSource: 'finish',
      captureKind: kind
    })
    setSending(false)
    track('sign_in_request', { source: 'finish', kind, outcome, results_email: true, resend })
    if (outcome === 'sent') {
      rememberPendingResultsEmail(value)
      setStep('sent')
      setCooldown(RESEND_SECONDS)
      return true
    }
    setError(outcome)
    return false
  }

  if (step === 'invite') {
    return (
      <div data-email-capture="invite" className={SLOT}>
        <button
          ref={inviteRef}
          type="button"
          onClick={open}
          aria-label="See where you land: get your final rank by email at 12:15 AM PT"
          className={chip}
        >
          <MailIcon />
          <InviteLabel />
        </button>
      </div>
    )
  }

  if (step === 'sent') {
    return (
      <div data-email-capture="sent" className="mt-2">
        <div role="status">
          <p className="text-sm font-medium text-neutral-900 dark:text-neutral-100">Check your email</p>
          <p className="mt-0.5 text-xs text-neutral-500 dark:text-neutral-400">
            Tap the link we sent to <span className="font-medium text-neutral-800 [overflow-wrap:anywhere] dark:text-neutral-200">{email.trim()}</span> to turn on your results email.
          </p>
        </div>
        {error && <p role="alert" className={`mt-1.5 ${alert}`}>{SIGN_IN_ERRORS[error]}</p>}
        <ResendLine compact cooldown={cooldown} onResend={() => send(true)} className="mt-0.5">
          <span aria-hidden="true">·</span>
          <button
            type="button"
            onClick={changeEmail}
            className="cursor-pointer rounded py-2 font-medium text-neutral-900 transition-colors hover:text-neutral-600 dark:text-neutral-100 dark:hover:text-neutral-300"
          >
            Change email
          </button>
        </ResendLine>
      </div>
    )
  }

  return (
    <form
      data-email-capture="form"
      onSubmit={event => { event.preventDefault(); void send() }}
      onKeyDown={event => { if (event.key === 'Escape') { event.preventDefault(); close() } }}
      noValidate
      aria-label="Get your final rank by email"
      className="mt-2"
      {...ignore}
    >
      <p id={hintId} className="text-balance text-xs text-neutral-500 dark:text-neutral-400">
        Your final rank, the median and the best time, emailed at 12:15 AM PT on days you play.
      </p>
      <div className="mt-2 flex items-center gap-2">
        {/* 16px text: iOS Safari zooms the page when a smaller field takes focus. */}
        <input
          ref={inputRef}
          type="email"
          name="setgame-email"
          inputMode="email"
          autoComplete="email"
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          enterKeyHint="send"
          {...ignore}
          value={email}
          onChange={event => { setEmail(event.target.value); setError(null) }}
          placeholder="you@example.com"
          aria-label="Email"
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${errorId} ${hintId}` : hintId}
          className={`text-field min-h-11 min-w-0 flex-1 rounded-full border bg-white px-4 text-base text-neutral-900 placeholder:text-neutral-400 focus:outline-none dark:bg-neutral-900 dark:text-neutral-100 ${
            error ? 'border-rose-400 focus:border-rose-500 dark:border-rose-500' : 'border-neutral-300 focus:border-neutral-500 dark:border-neutral-500 dark:focus:border-neutral-300'
          }`}
        />
        <button type="submit" disabled={sending} className={`${primaryButton} shrink-0 cursor-pointer`}>
          {sending ? 'Sending…' : 'Email me'}
        </button>
      </div>
      {error && <p id={errorId} role="alert" className={`mt-1.5 ${alert}`}>{SIGN_IN_ERRORS[error]}</p>}
      <div className="mt-1 flex items-center justify-between gap-2 text-left">
        <p className="pl-1 text-[11px] leading-snug text-neutral-500 dark:text-neutral-400">Plus a nudge if you miss a day. Unsubscribe anytime.</p>
        <button type="button" onClick={close} className={`${quiet} shrink-0`}>
          Not now
        </button>
      </div>
    </form>
  )
}

/** The invitation's words. The time goes when the card is too narrow for both. */
const InviteLabel: React.FC = () => (
  <span>
    See where you land
    <span className="font-normal text-neutral-500 max-[359px]:hidden dark:text-neutral-400"> · emailed at 12:15 AM PT</span>
  </span>
)

const MailIcon: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" className="h-3.5 w-3.5 shrink-0">
    <rect x="3" y="5" width="18" height="14" rx="2.5" />
    <path d="m4 7.5 8 6 8-6" />
  </svg>
)

const CheckIcon: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className="h-3.5 w-3.5 shrink-0 text-emerald-600 dark:text-emerald-400">
    <path d="m5 12.5 4.5 4.5L19 7.5" />
  </svg>
)

export default ResultsEmailLine
