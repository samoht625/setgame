import React, { useEffect, useId, useRef, useState } from 'react'
import { CloseIcon } from './Hud'
import { track } from '../lib/analytics'
import { primaryButton } from '../lib/buttons'
import {
  FEEDBACK_ERRORS,
  feedbackModeFromPath,
  MAX_CONTACT_LENGTH,
  MAX_FEEDBACK_LENGTH,
  MIN_FEEDBACK_LENGTH,
  submitFeedback,
  type FeedbackError,
  type FeedbackMode,
  type FeedbackSource
} from '../lib/feedback'
import { signedInEmail } from '../lib/player_id'

const OPEN_EVENT = 'setgame:feedback'

type OpenOptions = {
  source?: FeedbackSource
  mode?: FeedbackMode | null
}

/** Opens the lightweight in-app feedback modal from any menu or post-game surface. */
export function openFeedbackDialog(options: OpenOptions = {}): void {
  window.dispatchEvent(new CustomEvent<OpenOptions>(OPEN_EVENT, { detail: options }))
}

const ignorePasswordManagers = {
  'data-1p-ignore': true,
  'data-lpignore': 'true',
  'data-bwignore': 'true',
  'data-form-type': 'other'
} as const

/**
 * Subtle, lightweight feedback modal. Captures a message, optional contact
 * (prefilled when signed in, never required), and the current route context.
 */
const FeedbackDialog: React.FC = () => {
  const dialogRef = useRef<HTMLDialogElement | null>(null)
  const messageRef = useRef<HTMLTextAreaElement | null>(null)
  const [options, setOptions] = useState<OpenOptions | null>(null)
  const [accountEmail, setAccountEmail] = useState<string | null>(null)
  const [message, setMessage] = useState('')
  const [contact, setContact] = useState('')
  const [website, setWebsite] = useState('')
  const [step, setStep] = useState<'form' | 'sent'>('form')
  const [sending, setSending] = useState(false)
  const [error, setError] = useState<FeedbackError | null>(null)

  const titleId = useId()
  const messageId = useId()
  const contactId = useId()
  const contactHintId = useId()
  const honeypotId = useId()
  const errorId = useId()

  useEffect(() => {
    const onOpen = (event: Event) => {
      const detail = (event as CustomEvent<OpenOptions>).detail ?? {}
      const email = signedInEmail()
      setOptions(detail)
      setAccountEmail(email)
      setMessage('')
      setContact(email ?? '')
      setWebsite('')
      setStep('form')
      setSending(false)
      setError(null)
      if (dialogRef.current && !dialogRef.current.open) dialogRef.current.showModal()
    }
    window.addEventListener(OPEN_EVENT, onOpen)
    return () => window.removeEventListener(OPEN_EVENT, onOpen)
  }, [])

  useEffect(() => {
    if (options && step === 'form') messageRef.current?.focus()
  }, [options, step])

  const close = () => dialogRef.current?.close()

  const trimmedLength = message.trim().length
  const showCharCount = trimmedLength >= MAX_FEEDBACK_LENGTH - 400
  const contactInvalid = error === 'contact_too_long'
  const messageInvalid = Boolean(error && !contactInvalid && error !== 'rate_limited' && error !== 'failed')

  const send = async () => {
    if (sending) return

    const trimmedMessage = message.trim()
    const trimmedContact = contact.trim()

    if (trimmedMessage.length === 0) {
      setError('empty')
      messageRef.current?.focus()
      return
    }
    if (trimmedMessage.length < MIN_FEEDBACK_LENGTH) {
      setError('message_too_short')
      messageRef.current?.focus()
      return
    }
    if (trimmedMessage.length > MAX_FEEDBACK_LENGTH) {
      setError('message_too_long')
      messageRef.current?.focus()
      return
    }
    if (trimmedContact.length > MAX_CONTACT_LENGTH) {
      setError('contact_too_long')
      return
    }

    const path = window.location.pathname
    const mode = options?.mode ?? feedbackModeFromPath(path)

    setSending(true)
    setError(null)
    const outcome = await submitFeedback({
      message: trimmedMessage,
      contact: trimmedContact,
      website,
      path,
      mode
    })
    setSending(false)
    track('feedback_submit', {
      source: options?.source ?? 'menu',
      mode: mode ?? 'other',
      outcome
    })

    if (outcome === 'sent') {
      setStep('sent')
      return
    }
    setError(outcome)
  }

  return (
    <dialog
      ref={dialogRef}
      aria-labelledby={titleId}
      onClose={() => setOptions(null)}
      onClick={event => { if (event.target === dialogRef.current) close() }}
      className="animate-dialog-in m-auto w-[min(24rem,calc(100vw-2rem))] rounded-2xl border border-neutral-200 bg-white p-0 text-neutral-900 shadow-xl dark:border-neutral-600 dark:bg-neutral-900 dark:text-neutral-100"
    >
      {options && (
        <div className="relative p-5">
          <button
            type="button"
            onClick={close}
            aria-label="Close"
            className="absolute right-2 top-2 flex h-9 w-9 items-center justify-center rounded-full text-neutral-400 transition-colors hover:bg-neutral-100 hover:text-neutral-700 dark:text-neutral-500 dark:hover:bg-neutral-800 dark:hover:text-neutral-200"
          >
            <CloseIcon />
          </button>

          {step === 'form' ? (
            <form
              onSubmit={event => { event.preventDefault(); void send() }}
              noValidate
              aria-label="Send feedback"
              {...ignorePasswordManagers}
            >
              <h2 id={titleId} className="pr-8 text-base font-semibold">Send feedback</h2>
              <p className="mt-1 text-sm text-neutral-500 dark:text-neutral-400">
                Bug, idea, or rough edge? Let us know.
              </p>

              <div className="mt-4">
                <div className="flex items-baseline justify-between gap-2">
                  <label htmlFor={messageId} className="text-xs font-medium text-neutral-700 dark:text-neutral-300">
                    Message
                  </label>
                  {showCharCount && (
                    <span className={`text-xs tabular-nums ${trimmedLength > MAX_FEEDBACK_LENGTH ? 'text-rose-700 dark:text-rose-300' : 'text-neutral-400 dark:text-neutral-500'}`}>
                      {trimmedLength}/{MAX_FEEDBACK_LENGTH}
                    </span>
                  )}
                </div>
                <textarea
                  ref={messageRef}
                  id={messageId}
                  name="feedback-message"
                  rows={4}
                  value={message}
                  onChange={event => { setMessage(event.target.value); if (error) setError(null) }}
                  onKeyDown={event => {
                    if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') {
                      event.preventDefault()
                      void send()
                    }
                  }}
                  placeholder="What’s on your mind?"
                  aria-invalid={messageInvalid || undefined}
                  aria-describedby={messageInvalid ? errorId : undefined}
                  className={`text-field mt-1.5 block w-full resize-y rounded-xl border bg-white px-3.5 py-2.5 text-base leading-relaxed text-neutral-900 placeholder:text-neutral-400 focus:outline-none dark:bg-neutral-900 dark:text-neutral-100 ${
                    messageInvalid
                      ? 'border-rose-400 focus:border-rose-500 dark:border-rose-500'
                      : 'border-neutral-300 focus:border-neutral-500 dark:border-neutral-500 dark:focus:border-neutral-300'
                  }`}
                />
              </div>

              <div className="mt-3">
                <label htmlFor={contactId} className="block text-xs font-medium text-neutral-700 dark:text-neutral-300">
                  Email or contact <span className="font-normal text-neutral-400 dark:text-neutral-500">(optional)</span>
                </label>
                <input
                  id={contactId}
                  type="text"
                  name="feedback-contact"
                  inputMode="email"
                  autoComplete="email"
                  autoCapitalize="none"
                  autoCorrect="off"
                  spellCheck={false}
                  {...ignorePasswordManagers}
                  value={contact}
                  onChange={event => { setContact(event.target.value); if (error) setError(null) }}
                  placeholder="you@example.com"
                  aria-invalid={contactInvalid || undefined}
                  aria-describedby={contactInvalid ? `${errorId} ${contactHintId}` : contactHintId}
                  className={`text-field mt-1.5 min-h-11 w-full rounded-xl border bg-white px-3.5 text-base text-neutral-900 placeholder:text-neutral-400 focus:outline-none dark:bg-neutral-900 dark:text-neutral-100 ${
                    contactInvalid
                      ? 'border-rose-400 focus:border-rose-500 dark:border-rose-500'
                      : 'border-neutral-300 focus:border-neutral-500 dark:border-neutral-500 dark:focus:border-neutral-300'
                  }`}
                />
                <p id={contactHintId} className="mt-1 text-xs text-neutral-500 dark:text-neutral-400">
                  {accountEmail
                    ? 'Prefilled from your account. Clear it to send anonymously.'
                    : 'Only if you’d like a reply.'}
                </p>
              </div>

              {/* Hidden honeypot for automated bots; kept out of tab order and accessibility tree. */}
              <div aria-hidden="true" className="pointer-events-none absolute -left-[9999px] h-0 w-0 overflow-hidden opacity-0">
                <label htmlFor={honeypotId}>Website</label>
                <input
                  id={honeypotId}
                  type="text"
                  name="website"
                  tabIndex={-1}
                  autoComplete="off"
                  value={website}
                  onChange={event => setWebsite(event.target.value)}
                />
              </div>

              {error && (
                <p id={errorId} role="alert" className="mt-2.5 text-xs text-rose-700 dark:text-rose-300">
                  {FEEDBACK_ERRORS[error]}
                </p>
              )}

              <button type="submit" disabled={sending} className={`${primaryButton} mt-4 w-full`}>
                {sending ? 'Sending…' : 'Send feedback'}
              </button>
            </form>
          ) : (
            <div role="status">
              <h2 id={titleId} className="pr-8 text-base font-semibold">Thanks for the feedback</h2>
              <p className="mt-1.5 text-sm leading-relaxed text-neutral-500 dark:text-neutral-400">
                {contact.trim()
                  ? 'We read every note, and we’ll reach out if we have a follow-up.'
                  : 'We read every note.'}
              </p>
              <button type="button" onClick={close} className={`${primaryButton} mt-4 w-full`}>
                Done
              </button>
            </div>
          )}
        </div>
      )}
    </dialog>
  )
}

export default FeedbackDialog
