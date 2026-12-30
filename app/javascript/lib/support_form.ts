import { FEEDBACK_ERRORS, MIN_FEEDBACK_LENGTH, submitFeedback } from './feedback'

/** Sends the contact form on /support through the feedback API. */
export function initSupportForm(): void {
  const form = document.querySelector<HTMLFormElement>('#support-form')
  if (!form) return
  const message = form.querySelector<HTMLTextAreaElement>('textarea[name="message"]')
  const contact = form.querySelector<HTMLInputElement>('input[name="contact"]')
  const website = form.querySelector<HTMLInputElement>('input[name="website"]')
  const button = form.querySelector<HTMLButtonElement>('button[type="submit"]')
  const status = form.querySelector<HTMLElement>('[data-support-status]')
  if (!message || !contact || !website || !button || !status) return

  const show = (text: string, failed: boolean) => {
    status.textContent = text
    status.toggleAttribute('data-failed', failed)
  }

  button.disabled = false
  form.addEventListener('submit', async event => {
    event.preventDefault()
    if (button.disabled) return
    const text = message.value.trim()
    if (text.length < MIN_FEEDBACK_LENGTH) {
      show(FEEDBACK_ERRORS[text ? 'message_too_short' : 'empty'], true)
      message.focus()
      return
    }

    button.disabled = true
    show('Sending…', false)
    const replyTo = contact.value.trim()
    const outcome = await submitFeedback({
      message: text,
      contact: replyTo,
      website: website.value,
      path: '/support',
      mode: null
    })
    button.disabled = false

    if (outcome === 'sent') {
      message.value = ''
      show(replyTo ? `Thanks, we got your message and will reply to ${replyTo}.` : 'Thanks, we got your message.', false)
    } else {
      show(FEEDBACK_ERRORS[outcome], true)
    }
  })
}
