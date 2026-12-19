import React, { useEffect, useId, useRef, useState } from 'react'
import { CloseIcon } from './Hud'
import { track } from '../lib/analytics'
import { primaryButton, quietButton } from '../lib/buttons'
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
import { opener } from '../lib/opener'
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

// A quiet button's hover is a tint of the surface it sits on: the card's white, or the page behind the card.
const TRIGGER_SURFACE = {
  card: `${quietButton} active:bg-neutral-200/70 dark:active:bg-neutral-700`,
  page: 'inline-flex min-h-9 cursor-pointer items-center justify-center rounded-full px-3 text-xs font-medium text-neutral-600 transition-colors hover:bg-neutral-200/70 hover:text-neutral-900 active:bg-neutral-200 dark:text-neutral-400 dark:hover:bg-neutral-800 dark:hover:text-neutral-100 dark:active:bg-neutral-700'
} as const

/**
 * The quiet way in after a game: a small mark and one word, under everything
 * else the result has to say. The pill is 36px tall like the other quiet
 * buttons; its tap area is the 44px a thumb wants.
 */
export const FeedbackTrigger: React.FC<{ mode: FeedbackMode; surface?: keyof typeof TRIGGER_SURFACE }> = ({ mode, surface = 'card' }) => (
  <button
    type="button"
    data-feedback-trigger
    onClick={() => openFeedbackDialog({ source: 'result', mode })}
    className={`${TRIGGER_SURFACE[surface]} relative gap-1.5 before:absolute before:inset-x-0 before:-inset-y-1`}
  >
    <NoteIcon />
    Feedback
  </button>
)

const NoteIcon: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" className="size-3.5 shrink-0 opacity-70">
    <path d="M20 11.5a7.5 7.5 0 0 1-11.1 6.6L4 19.5l1.4-4.4A7.5 7.5 0 1 1 20 11.5Z" />
  </svg>
)

const CheckIcon: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className="size-4 shrink-0 text-emerald-600 dark:text-emerald-400">
    <path d="m5 12.5 4.5 4.5L19 7.5" />
  </svg>
)

const ignorePasswordManagers = {
  'data-1p-ignore': true,
  'data-lpignore': 'true',
  'data-bwignore': 'true',
  'data-form-type': 'other'
} as const

const field = 'text-field w-full border bg-white px-4 text-base text-neutral-900 placeholder:text-neutral-400 focus:outline-none dark:bg-neutral-900 dark:text-neutral-100 dark:placeholder:text-neutral-500'
const fieldBorder = 'border-neutral-300 focus:border-neutral-500 dark:border-neutral-500 dark:focus:border-neutral-300'
const fieldBorderInvalid = 'border-rose-400 focus:border-rose-500 dark:border-rose-500'
// Notes under a field line up with the text inside it.
const fieldNote = 'px-4 text-xs'
const errorInk = 'text-rose-700 dark:text-rose-300'

/**
 * The feedback form: a note, an email for a reply if the player wants one
 * (prefilled when signed in, never required) and the page it was sent from.
 *
 * A note that's closed before it's sent is still there when the dialog opens
 * again. On touch screens the dialog sits at the top, so the keyboard comes up
 * under it and never over Send.
 */
const FeedbackDialog: React.FC = () => {
  const dialogRef = useRef<HTMLDialogElement | null>(null)
  const messageRef = useRef<HTMLTextAreaElement | null>(null)
  const doneRef = useRef<HTMLButtonElement | null>(null)
  const returnTo = useRef<HTMLElement | null>(null)
  const pressedOutside = useRef(false)
  const contactEdited = useRef(false)
  const [options, setOptions] = useState<OpenOptions | null>(null)
  const [accountEmail, setAccountEmail] = useState<string | null>(null)
  const [message, setMessage] = useState('')
  const [contact, setContact] = useState('')
  const [website, setWebsite] = useState('')
  const [step, setStep] = useState<'form' | 'sent'>('form')
  const [sending, setSending] = useState(false)
  const [error, setError] = useState<FeedbackError | null>(null)
  const [replyTo, setReplyTo] = useState('')

  const titleId = useId()
  const honeypotId = useId()
  const errorId = useId()
  const contactHintId = useId()
  const open = options !== null

  useEffect(() => {
    const onOpen = (event: Event) => {
      const dialog = dialogRef.current
      if (!dialog || dialog.open) return
      const email = signedInEmail()
      returnTo.current = opener()
      setOptions((event as CustomEvent<OpenOptions>).detail ?? {})
      setAccountEmail(email)
      if (!contactEdited.current) setContact(email ?? '')
      setStep('form')
      setError(null)
      dialog.showModal()
    }
    window.addEventListener(OPEN_EVENT, onOpen)
    return () => window.removeEventListener(OPEN_EVENT, onOpen)
  }, [])

  // The note takes focus when the form shows, with the caret after a kept draft; Done takes it once the note is sent.
  useEffect(() => {
    if (!options) return
    if (step === 'sent') return doneRef.current?.focus()
    const note = messageRef.current
    if (!note) return
    note.focus()
    note.setSelectionRange(note.value.length, note.value.length)
  }, [options, step])

  // The page behind can't be reached; don't let it scroll either.
  useEffect(() => {
    if (!open) return
    const previous = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => {
      document.body.style.overflow = previous
    }
  }, [open])

  const close = () => dialogRef.current?.close()

  const onClose = () => {
    setOptions(null)
    // From the menu, what had focus is a row that's gone: the menu's button gets it instead.
    if (returnTo.current?.isConnected) returnTo.current.focus({ preventScroll: true })
    returnTo.current = null
  }

  const trimmedLength = message.trim().length
  const showCharCount = trimmedLength >= MAX_FEEDBACK_LENGTH - 400
  const contactInvalid = error === 'contact_too_long'
  const sendFailed = error === 'rate_limited' || error === 'failed'
  const messageInvalid = error !== null && !contactInvalid && !sendFailed
  const errorText = error ? FEEDBACK_ERRORS[error] : null
  const fromAccount = accountEmail !== null && contact.trim() === accountEmail

  const send = async () => {
    if (sending) return

    const trimmedMessage = message.trim()
    const trimmedContact = contact.trim()

    const invalid: FeedbackError | null =
      trimmedMessage.length === 0 ? 'empty'
        : trimmedMessage.length < MIN_FEEDBACK_LENGTH ? 'message_too_short'
          : trimmedMessage.length > MAX_FEEDBACK_LENGTH ? 'message_too_long'
            : trimmedContact.length > MAX_CONTACT_LENGTH ? 'contact_too_long'
              : null
    if (invalid) {
      setError(invalid)
      if (invalid !== 'contact_too_long') messageRef.current?.focus()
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
      setReplyTo(trimmedContact)
      setMessage('')
      setStep('sent')
      return
    }
    setError(outcome)
  }

  return (
    <dialog
      ref={dialogRef}
      data-feedback-dialog
      aria-labelledby={titleId}
      onClose={onClose}
      // A click outside the panel closes it, but not a drag that began in the note and ended outside.
      onPointerDown={event => { pressedOutside.current = event.target === event.currentTarget }}
      onClick={event => { if (event.target === event.currentTarget && pressedOutside.current) close() }}
      // Escape belongs to the dialog; don't let it also close the side panel behind it.
      onKeyDown={event => { if (event.key === 'Escape') event.stopPropagation() }}
      className="animate-dialog-in m-auto max-h-[calc(100dvh-env(safe-area-inset-top,0px)-1.5rem)] w-[min(24rem,calc(100vw-1.5rem))] flex-col overflow-hidden rounded-2xl border border-neutral-200 bg-white p-0 text-neutral-900 shadow-xl open:flex pointer-coarse:mt-[calc(env(safe-area-inset-top,0px)+0.75rem)] dark:border-neutral-600 dark:bg-neutral-900 dark:text-neutral-100"
    >
      {options && (
        <div className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain p-5">
          <button
            type="button"
            onClick={close}
            aria-label="Close"
            className="absolute right-2 top-2 flex h-9 w-9 items-center justify-center rounded-full text-neutral-400 transition-colors before:absolute before:-inset-1 hover:bg-neutral-100 hover:text-neutral-700 active:bg-neutral-200/70 dark:text-neutral-500 dark:hover:bg-neutral-800 dark:hover:text-neutral-200 dark:active:bg-neutral-700"
          >
            <CloseIcon />
          </button>

          {step === 'form' ? (
            <form
              onSubmit={event => { event.preventDefault(); void send() }}
              onKeyDown={event => {
                if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') {
                  event.preventDefault()
                  void send()
                }
              }}
              noValidate
              aria-label="Send feedback"
              aria-busy={sending || undefined}
              {...ignorePasswordManagers}
            >
              <h2 id={titleId} className="pr-8 text-base font-semibold">Feedback</h2>
              <p className="mt-1 text-sm text-neutral-500 dark:text-neutral-400">
                Bug, idea or rough edge? Let us know.
              </p>

              <textarea
                ref={messageRef}
                name="feedback-message"
                rows={4}
                value={message}
                readOnly={sending}
                onChange={event => { setMessage(event.target.value); if (error) setError(null) }}
                placeholder="What’s on your mind?"
                aria-label="Your feedback"
                aria-keyshortcuts="Meta+Enter Control+Enter"
                aria-invalid={messageInvalid || undefined}
                aria-describedby={messageInvalid ? errorId : undefined}
                // Grows with the note where the browser can size a field to its content, and scrolls inside past that:
                // sooner on touch screens, where Send has to stay above the keyboard.
                className={`${field} mt-4 block max-h-[min(15rem,40dvh)] min-h-30 resize-none pointer-coarse:max-h-[min(10rem,30dvh)] rounded-2xl py-3 leading-6 field-sizing-content ${messageInvalid ? fieldBorderInvalid : fieldBorder}`}
              />
              {(messageInvalid || showCharCount) && (
                <div className={`${fieldNote} mt-1.5 flex items-baseline justify-between gap-3`}>
                  {messageInvalid
                    ? <p id={errorId} role="alert" className={errorInk}>{errorText}</p>
                    : <span />}
                  {showCharCount && (
                    <span data-feedback-count className={`shrink-0 tabular-nums ${trimmedLength > MAX_FEEDBACK_LENGTH ? errorInk : 'text-neutral-500 dark:text-neutral-400'}`}>
                      {trimmedLength.toLocaleString()} / {MAX_FEEDBACK_LENGTH.toLocaleString()}
                    </span>
                  )}
                </div>
              )}

              <input
                type="text"
                name="feedback-contact"
                inputMode="email"
                enterKeyHint="send"
                autoComplete="email"
                autoCapitalize="none"
                autoCorrect="off"
                spellCheck={false}
                {...ignorePasswordManagers}
                value={contact}
                readOnly={sending}
                onChange={event => { contactEdited.current = true; setContact(event.target.value); if (error) setError(null) }}
                placeholder="Email for a reply (optional)"
                aria-label="Email for a reply (optional)"
                aria-invalid={contactInvalid || undefined}
                aria-describedby={contactInvalid ? errorId : fromAccount ? contactHintId : undefined}
                className={`${field} mt-2 min-h-11 rounded-full ${contactInvalid ? fieldBorderInvalid : fieldBorder}`}
              />
              {contactInvalid
                ? <p id={errorId} role="alert" className={`${fieldNote} ${errorInk} mt-1.5`}>{errorText}</p>
                : fromAccount && (
                  <p id={contactHintId} className={`${fieldNote} mt-1.5 text-neutral-500 dark:text-neutral-400`}>
                    From your account. Clear it to skip a reply.
                  </p>
                )}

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

              {sendFailed && (
                <p id={errorId} role="alert" className={`${fieldNote} ${errorInk} mt-3`}>{errorText}</p>
              )}
              <button type="submit" disabled={sending} className={`${primaryButton} mt-3 w-full active:bg-neutral-800 dark:active:bg-neutral-400`}>
                {sending ? 'Sending…' : 'Send feedback'}
              </button>
            </form>
          ) : (
            <div role="status" className="animate-menu-in">
              <h2 id={titleId} className="flex items-center gap-1.5 pr-8 text-base font-semibold">
                <CheckIcon />
                Thanks for the feedback
              </h2>
              <p className="mt-1 text-sm leading-relaxed text-neutral-500 dark:text-neutral-400">
                {replyTo ? (
                  <>We read every note. If there’s a follow-up, it’ll come to <span className="break-all text-neutral-900 dark:text-neutral-100">{replyTo}</span>.</>
                ) : 'We read every note.'}
              </p>
              <button ref={doneRef} type="button" onClick={close} className={`${primaryButton} mt-4 w-full active:bg-neutral-800 dark:active:bg-neutral-400`}>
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
