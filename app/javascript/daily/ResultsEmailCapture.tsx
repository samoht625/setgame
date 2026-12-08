import React, { useEffect, useId, useRef, useState } from 'react'
import { EMAIL_PATTERN, recordEmailCapturePrompt, requestSignIn, type SignInRequest } from '../lib/account'
import { track } from '../lib/analytics'
import { primaryButtonSmall } from '../lib/buttons'
import ResendLine from '../components/ResendLine'

const RESEND_SECONDS = 30

const ERRORS: Record<Exclude<SignInRequest, 'sent'> | 'empty', string> = {
  empty: 'Enter your email.',
  invalid_email: 'That doesn’t look like an email.',
  rate_limited: 'Too many tries. Try again in a few minutes.',
  failed: 'Couldn’t send the email. Try again.'
}

const ignore = { 'data-1p-ignore': true, 'data-lpignore': 'true', 'data-bwignore': 'true', 'data-form-type': 'other' } as const

interface ResultsEmailCaptureProps {
  kind: 'daily' | 'puzzle'
  day?: string
}

/**
 * Inline finish-screen prompt shown next to a player's time when signed out:
 * one email field to receive their final rank at midnight PT and attach this
 * browser's scores to their account via the existing passwordless confirm flow.
 */
const ResultsEmailCapture: React.FC<ResultsEmailCaptureProps> = ({ kind, day }) => {
  const [email, setEmail] = useState('')
  const [step, setStep] = useState<'form' | 'sending' | 'sent'>('form')
  const [error, setError] = useState<keyof typeof ERRORS | null>(null)
  const [cooldown, setCooldown] = useState(0)
  const reportedKeyRef = useRef<string | null>(null)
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

  const send = async (resend = false): Promise<boolean> => {
    const value = email.trim()
    if (value === '' || !EMAIL_PATTERN.test(value)) {
      setError(value === '' ? 'empty' : 'invalid_email')
      return false
    }
    if (!resend) setStep('sending')
    setError(null)
    const outcome = await requestSignIn(value, {
      resultsEmail: true,
      captureSource: 'finish',
      captureKind: kind
    })
    track('sign_in_request', { source: 'finish', kind, outcome, results_email: true, resend })
    if (outcome === 'sent') {
      setStep('sent')
      setCooldown(RESEND_SECONDS)
      return true
    }
    if (!resend) setStep('form')
    setError(outcome)
    return false
  }

  return (
    <div
      data-email-capture
      className="mt-3 rounded-xl border border-neutral-200 bg-neutral-50/80 p-3 text-left dark:border-neutral-700 dark:bg-neutral-800/50"
    >
      {step === 'sent' ? (
        <div role="status" className="text-center">
          <p className="text-sm font-semibold text-neutral-900 dark:text-neutral-100">Check your email</p>
          <p className="mt-0.5 text-xs text-neutral-500 dark:text-neutral-400">
            We sent a confirm link to <span className="break-all font-medium text-neutral-900 dark:text-neutral-100">{email.trim()}</span>.
          </p>
          {error && <p role="alert" className="mt-1.5 text-xs text-rose-700 dark:text-rose-300">{ERRORS[error]}</p>}
          <ResendLine cooldown={cooldown} onResend={() => send(true)} className="mt-1" />
        </div>
      ) : (
        <form onSubmit={event => { event.preventDefault(); void send() }} noValidate aria-label="See where you landed" {...ignore}>
          <p className="text-sm font-semibold text-neutral-900 dark:text-neutral-100">See where you landed</p>
          <p className="mt-0.5 text-xs text-neutral-500 dark:text-neutral-400">
            Get your final rank, median &amp; best at midnight PT.
          </p>
          <div className="mt-2.5 flex items-center gap-2">
            <input
              type="email"
              name="setgame-email"
              inputMode="email"
              autoComplete="email"
              autoCapitalize="none"
              autoCorrect="off"
              spellCheck={false}
              {...ignore}
              value={email}
              onChange={event => { setEmail(event.target.value); setError(null) }}
              placeholder="you@example.com"
              aria-label="Email"
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? errorId : undefined}
              className={`text-field min-h-9 min-w-0 flex-1 rounded-full border bg-white px-3.5 text-sm text-neutral-900 placeholder:text-neutral-400 focus:outline-none dark:bg-neutral-900 dark:text-neutral-100 ${
                error ? 'border-rose-400 focus:border-rose-500 dark:border-rose-500' : 'border-neutral-300 focus:border-neutral-500 dark:border-neutral-600 dark:focus:border-neutral-400'
              }`}
            />
            <button type="submit" disabled={step === 'sending'} className={`${primaryButtonSmall} shrink-0 cursor-pointer`}>
              {step === 'sending' ? 'Sending…' : 'Email me'}
            </button>
          </div>
          {error && <p id={errorId} role="alert" className="mt-1.5 px-1 text-xs text-rose-700 dark:text-rose-300">{ERRORS[error]}</p>}
        </form>
      )}
    </div>
  )
}

export default ResultsEmailCapture
