import React, { useEffect, useRef, useState } from 'react'
import { CloseIcon } from './Hud'
import { getReminder, onReminderChange, refreshReminder, saveReminder, DEFAULT_REMINDER_MINUTES, type ReminderSetting } from '../lib/reminder'
import { primaryButtonSmall, secondaryButtonSmall } from '../lib/buttons'
import { showToast } from '../lib/toast'

const OPEN_EVENT = 'setgame:reminder-settings'

export function openReminderDialog(): void {
  window.dispatchEvent(new Event(OPEN_EVENT))
}

/** "Results email" from the header menu (signed in). Closes on save so a second tap can't flip it back. */
const ReminderDialog: React.FC = () => {
  const ref = useRef<HTMLDialogElement | null>(null)
  const [open, setOpen] = useState(false)
  const [setting, setSetting] = useState<ReminderSetting>({ enabled: false, minutes: DEFAULT_REMINDER_MINUTES })
  const [saving, setSaving] = useState(false)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    const onOpen = () => {
      setSetting(getReminder() ?? { enabled: false, minutes: DEFAULT_REMINDER_MINUTES })
      setFailed(false)
      setSaving(false)
      setOpen(true)
      if (ref.current && !ref.current.open) ref.current.showModal()
      void refreshReminder()
    }
    window.addEventListener(OPEN_EVENT, onOpen)
    return () => window.removeEventListener(OPEN_EVENT, onOpen)
  }, [])

  useEffect(() => {
    if (!open) return
    return onReminderChange(setSetting)
  }, [open])

  const close = () => ref.current?.close()
  const apply = async (next: ReminderSetting) => {
    setSaving(true)
    setFailed(false)
    const ok = await saveReminder(next)
    setSaving(false)
    if (!ok) {
      setFailed(true)
      return
    }
    close()
    showToast(next.enabled ? 'Results email turned on' : 'Results email turned off')
  }

  return (
    <dialog
      ref={ref}
      aria-labelledby="reminder-dialog-title"
      onClose={() => setOpen(false)}
      onClick={event => { if (event.target === ref.current) close() }}
      className="animate-dialog-in m-auto w-[min(22rem,calc(100vw-2rem))] rounded-2xl border border-neutral-200 bg-white p-0 text-neutral-900 shadow-xl dark:border-neutral-600 dark:bg-neutral-900 dark:text-neutral-100"
    >
      {open && (
        <div className="relative p-5">
          <h2 id="reminder-dialog-title" className="pr-8 text-base font-semibold">
            Results email
            <span className="ml-1.5 text-sm font-normal text-neutral-400 dark:text-neutral-400">{setting.enabled ? 'On' : 'Off'}</span>
          </h2>
          <button
            type="button"
            onClick={close}
            aria-label="Close"
            className="absolute right-2 top-2 flex h-9 w-9 items-center justify-center rounded-full text-neutral-400 transition-colors hover:bg-neutral-100 hover:text-neutral-700 dark:text-neutral-500 dark:hover:bg-neutral-800 dark:hover:text-neutral-200"
          >
            <CloseIcon />
          </button>
          <p className={`mt-2 text-pretty text-sm leading-relaxed transition-colors ${setting.enabled ? 'text-neutral-700 dark:text-neutral-200' : 'text-neutral-500 dark:text-neutral-400'}`}>
            Your final rank, the median and the best time, and your streak, emailed at 12:15 AM Pacific on days you play. Plus a nudge if you miss a day.
          </p>
          <div className="mt-4 flex items-center gap-3">
            <button
              type="button"
              disabled={saving}
              onClick={() => void apply({ ...setting, enabled: !setting.enabled })}
              className={setting.enabled ? secondaryButtonSmall : primaryButtonSmall}
            >
              {saving ? (setting.enabled ? 'Turning off…' : 'Turning on…') : (setting.enabled ? 'Turn off' : 'Turn on')}
            </button>
            {failed && <p role="status" className="text-xs text-rose-700 dark:text-rose-300">Couldn’t save. Try again.</p>}
          </div>
        </div>
      )}
    </dialog>
  )
}

export default ReminderDialog
