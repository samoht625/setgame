import React, { useEffect, useId, useLayoutEffect, useRef, useState } from 'react'
import { holdFocusZoom } from '../lib/focus_zoom'
import { NAME_HINT, NAME_MAX_LENGTH, cleanName } from '../lib/player_name'
import { noAutofill } from '../lib/no_autofill'
import { primaryButton, secondaryButton } from '../lib/buttons'

interface NameEditorProps {
  initial: string
  /** Resolves false when the name couldn't be saved (e.g. offline). */
  onSave: (name: string) => Promise<boolean> | boolean
  /** Escape calls this; without it Escape does nothing. */
  onCancel?: () => void
  /**
   * In a leaderboard row, where the name is: the field takes its type from
   * the row (family, size, weight, spacing, line height and colour are all
   * inherited) and its text starts where the name's does, so the name is
   * edited in place and the row keeps its height.
   */
  inline?: boolean
  /** Off where focusing would pop up a phone keyboard over the page uninvited. */
  autoFocus?: boolean
  /** Field on its own row, then Cancel and Save as full-size buttons (dialogs). */
  stacked?: boolean
}

/** A name field with Save: Enter saves, Escape cancels. */
const NameEditor: React.FC<NameEditorProps> = ({ initial, onSave, onCancel, inline = false, autoFocus = true, stacked = false }) => {
  const [value, setValue] = useState(initial)
  const [saving, setSaving] = useState(false)
  const [failed, setFailed] = useState(false)
  const inputRef = useRef<HTMLInputElement | null>(null)
  const hintId = useId()
  const cleaned = cleanName(value)
  const invalid = cleaned === null
  const canSave = !saving && Boolean(cleaned)

  // The row's type is under 16px. Set before the field takes focus (a layout effect runs ahead of the one below).
  useLayoutEffect(() => (inline ? holdFocusZoom() : undefined), [inline])

  useEffect(() => {
    if (!autoFocus) return
    inputRef.current?.focus()
    inputRef.current?.select()
  }, [])

  const submit = async (event: React.FormEvent) => {
    event.preventDefault()
    if (!cleaned || saving) return
    setSaving(true)
    setFailed(false)
    const ok = await onSave(cleaned)
    setSaving(false)
    if (!ok) setFailed(true)
  }

  const message = invalid ? NAME_HINT : failed ? 'Couldn’t save. Try again.' : null

  return (
    <form onSubmit={submit} className="min-w-0 flex-1" data-form-type="other" data-1p-ignore autoComplete="off">
      <div className="flex min-w-0 items-center gap-1.5">
        <input
          ref={inputRef}
          value={value}
          onChange={event => { setValue(event.target.value); setFailed(false) }}
          onKeyDown={event => { if (event.key === 'Escape' && onCancel) { event.preventDefault(); event.stopPropagation(); onCancel() } }}
          aria-label="Your name"
          aria-invalid={invalid || undefined}
          aria-describedby={message ? hintId : undefined}
          placeholder="Your name"
          maxLength={NAME_MAX_LENGTH}
          {...noAutofill}
          spellCheck={false}
          enterKeyHint="done"
          // On its own the field has 16px text, so phones don't zoom in on focus. In a row it sets no type at all:
          // an input inherits its font, letter spacing and colour. Its box reaches 6px left of the text (a 1px
          // border and 5px of padding, taken back by the margin) and is no taller than the row's line plus its margin.
          className={`text-field min-w-0 flex-1 border bg-white placeholder:text-neutral-400 focus:outline-none dark:bg-neutral-900 ${
            inline ? '-my-1 -ml-1.5 h-7 rounded-md pl-[5px] pr-1.5 dark:placeholder:text-neutral-500' : `rounded-full text-base text-neutral-900 dark:text-neutral-100 ${stacked ? 'h-11 px-4' : 'h-10 px-4'}`
          } ${invalid ? 'border-rose-400 focus:border-rose-500' : 'border-neutral-300 focus:border-neutral-500 dark:border-neutral-500 dark:focus:border-neutral-300'}`}
        />
        {!stacked && (
          <button
            type="submit"
            disabled={!canSave}
            className={`shrink-0 rounded-full bg-neutral-900 font-medium text-white transition-colors hover:bg-neutral-700 disabled:opacity-50 dark:bg-neutral-100 dark:text-neutral-900 dark:hover:bg-neutral-300 ${
              inline ? '-my-1 h-7 px-2.5 text-xs' : 'h-10 px-4 text-sm'
            }`}
          >
            {saving ? 'Saving…' : 'Save'}
          </button>
        )}
      </div>
      {message && (
        <p id={hintId} role="status" className={`mt-1 text-left text-[11px] ${invalid || failed ? 'text-rose-700 dark:text-rose-300' : ''}`}>
          {message}
        </p>
      )}
      {stacked && (
        <div className="mt-4 flex gap-2">
          {onCancel && (
            <button type="button" onClick={onCancel} className={`${secondaryButton} flex-1`}>Cancel</button>
          )}
          <button type="submit" disabled={!canSave} className={`${primaryButton} flex-1`}>
            {saving ? 'Saving…' : 'Save'}
          </button>
        </div>
      )}
    </form>
  )
}

export default NameEditor
