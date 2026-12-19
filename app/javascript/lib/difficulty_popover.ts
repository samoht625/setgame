import { formatTime } from '../solitaire/time'
import type { DayDifficulty } from './solo_api'

const POPOVER_ID = 'difficulty-popover'
const VIEWPORT_MARGIN = 8
const OFFSET_Y = 8

type BadgeMeta = {
  label: string
  pace: string
  badgeClass: string
}

export function difficultyMeta(difficulty: DayDifficulty): BadgeMeta {
  switch (difficulty) {
    case 'easy':
      return {
        label: 'Easy',
        pace: 'Faster than typical',
        badgeClass: 'bg-emerald-100/80 text-emerald-800 ring-emerald-600/20 dark:bg-emerald-900/50 dark:text-emerald-200 dark:ring-emerald-400/30'
      }
    case 'medium':
      return {
        label: 'Medium',
        pace: 'Typical pace',
        badgeClass: 'bg-amber-100/80 text-amber-900 ring-amber-600/20 dark:bg-amber-900/50 dark:text-amber-200 dark:ring-amber-400/30'
      }
    case 'hard':
      return {
        label: 'Hard',
        pace: 'Slower than typical',
        badgeClass: 'bg-rose-100/80 text-rose-800 ring-rose-600/20 dark:bg-rose-900/50 dark:text-rose-200 dark:ring-rose-400/30'
      }
    default: {
      const unknown: never = difficulty
      throw new Error(`Unknown difficulty: ${String(unknown)}`)
    }
  }
}

function parseDifficulty(value: string | undefined): DayDifficulty | null {
  if (value === 'easy' || value === 'medium' || value === 'hard') return value
  return null
}

function parseMs(value: string | undefined): number | null {
  if (!value) return null
  const num = Number(value)
  return Number.isFinite(num) && num >= 0 ? num : null
}

function modePlural(kind: string | undefined): string {
  return kind === 'puzzle' ? 'Puzzles' : 'Daily Deals'
}

function clearNativeTitle(el: HTMLElement): void {
  if (el.hasAttribute('title')) el.removeAttribute('title')
}

function buildRow(term: string, value: string): HTMLDivElement {
  const row = document.createElement('div')
  row.className = 'flex items-baseline justify-between gap-3'

  const dt = document.createElement('dt')
  dt.className = 'text-neutral-500 dark:text-neutral-400'
  dt.textContent = term

  const dd = document.createElement('dd')
  dd.className = 'font-semibold tabular-nums text-neutral-900 dark:text-neutral-100'
  dd.textContent = value

  row.append(dt, dd)
  return row
}

function renderPopover(popover: HTMLElement, trigger: HTMLElement): boolean {
  const difficulty = parseDifficulty(trigger.dataset.difficultyBadge)
  const bestMs = parseMs(trigger.dataset.bestMs)
  const medianMs = parseMs(trigger.dataset.medianMs)
  const count = parseMs(trigger.dataset.count)
  if (!difficulty || bestMs === null || medianMs === null || count === null) return false

  const p25Ms = parseMs(trigger.dataset.p25Ms)
  const p75Ms = parseMs(trigger.dataset.p75Ms)
  const meta = difficultyMeta(difficulty)

  const header = document.createElement('div')
  header.className = 'flex items-center gap-1.5'

  const pill = document.createElement('span')
  pill.className = `inline-flex items-center rounded-full px-1.5 py-px text-[10px] font-semibold leading-4 tracking-wide ring-1 ring-inset ${meta.badgeClass}`
  pill.textContent = meta.label

  const pace = document.createElement('span')
  pace.className = 'text-[11px] font-medium text-neutral-600 dark:text-neutral-300'
  pace.textContent = meta.pace

  header.append(pill, pace)

  const list = document.createElement('dl')
  list.className = 'mt-2 space-y-1 border-t border-neutral-100 pt-2 dark:border-neutral-800'
  list.append(buildRow('Best', formatTime(bestMs)))
  list.append(buildRow('Median', formatTime(medianMs)))
  if (p25Ms !== null && p75Ms !== null) {
    list.append(buildRow('Middle half (Q1–Q3)', `${formatTime(p25Ms)}–${formatTime(p75Ms)}`))
  }

  const footer = document.createElement('p')
  footer.className = 'mt-2 border-t border-neutral-100 pt-1.5 text-[11px] text-neutral-500 dark:border-neutral-800 dark:text-neutral-400'
  footer.textContent = `${count} ${count === 1 ? 'finisher' : 'finishers'} · vs past ${modePlural(trigger.dataset.kind)}`

  popover.replaceChildren(header, list, footer)
  return true
}

function positionPopover(popover: HTMLElement, trigger: HTMLElement): void {
  const triggerRect = trigger.getBoundingClientRect()
  const tipRect = popover.getBoundingClientRect()
  const vw = window.innerWidth
  const vh = window.innerHeight

  const centeredLeft = triggerRect.left + triggerRect.width / 2 - tipRect.width / 2
  const maxLeft = Math.max(VIEWPORT_MARGIN, vw - tipRect.width - VIEWPORT_MARGIN)
  const left = Math.min(Math.max(VIEWPORT_MARGIN, centeredLeft), maxLeft)

  const aboveTop = triggerRect.top - tipRect.height - OFFSET_Y
  const belowTop = triggerRect.bottom + OFFSET_Y
  let top = aboveTop
  if (aboveTop < VIEWPORT_MARGIN && belowTop + tipRect.height <= vh - VIEWPORT_MARGIN) {
    top = belowTop
  } else if (aboveTop < VIEWPORT_MARGIN) {
    top = Math.min(Math.max(VIEWPORT_MARGIN, belowTop), Math.max(VIEWPORT_MARGIN, vh - tipRect.height - VIEWPORT_MARGIN))
  }

  popover.style.left = `${Math.round(left)}px`
  popover.style.top = `${Math.round(top)}px`
}

function closestBadge(target: EventTarget | null): HTMLElement | null {
  return target instanceof Element ? target.closest<HTMLElement>('[data-difficulty-badge]') : null
}

let initialized = false

/**
 * Delegated popover for every [data-difficulty-badge] on the page — archive rows
 * (including infinite-scrolled pages), archived day pages, and live leaderboards.
 * Supports mouse hover, keyboard focus/Escape/Enter/Space, and touch tap without
 * triggering parent tile links, always clamped inside the viewport.
 */
export function initDifficultyPopovers(): void {
  if (initialized || typeof document === 'undefined') return
  initialized = true

  const popover = document.createElement('div')
  popover.id = POPOVER_ID
  popover.setAttribute('role', 'tooltip')
  popover.hidden = true
  popover.className = 'pointer-events-none fixed left-0 top-0 z-[60] w-60 max-w-[calc(100vw-1rem)] rounded-xl border border-neutral-200 bg-white px-3.5 py-2.5 text-left text-xs shadow-lg dark:border-neutral-600 dark:bg-neutral-900'
  document.body.appendChild(popover)

  let activeTrigger: HTMLElement | null = null
  let pinnedTrigger: HTMLElement | null = null
  let lastPointerType = ''

  const close = () => {
    if (activeTrigger) {
      activeTrigger.removeAttribute('aria-describedby')
      activeTrigger.setAttribute('aria-expanded', 'false')
      activeTrigger = null
    }
    popover.hidden = true
  }

  const dismiss = () => {
    pinnedTrigger = null
    close()
  }

  const open = (trigger: HTMLElement) => {
    clearNativeTitle(trigger)
    if (activeTrigger && activeTrigger !== trigger) {
      activeTrigger.removeAttribute('aria-describedby')
      activeTrigger.setAttribute('aria-expanded', 'false')
    }
    if (!renderPopover(popover, trigger)) {
      close()
      return
    }
    activeTrigger = trigger
    trigger.setAttribute('aria-describedby', POPOVER_ID)
    trigger.setAttribute('aria-expanded', 'true')
    popover.hidden = false
    positionPopover(popover, trigger)
  }

  document.addEventListener('pointerdown', event => {
    lastPointerType = event.pointerType
    if (pinnedTrigger && !closestBadge(event.target)) {
      dismiss()
    }
  }, { passive: true })

  document.addEventListener('pointerover', event => {
    if (event.pointerType !== 'mouse') return
    const trigger = closestBadge(event.target)
    if (!trigger) return
    if (pinnedTrigger && pinnedTrigger !== trigger) pinnedTrigger = null
    open(trigger)
  })

  document.addEventListener('pointerout', event => {
    if (event.pointerType !== 'mouse' || !activeTrigger) return
    const leaving = closestBadge(event.target)
    if (leaving !== activeTrigger) return
    const entering = closestBadge(event.relatedTarget)
    if (entering === activeTrigger) return
    if (pinnedTrigger === activeTrigger || document.activeElement === activeTrigger) return
    close()
  })

  document.addEventListener('focusin', event => {
    const trigger = closestBadge(event.target)
    if (!trigger) return
    if (lastPointerType === 'touch') return
    open(trigger)
  })

  document.addEventListener('focusout', event => {
    if (!activeTrigger) return
    const leaving = closestBadge(event.target)
    if (leaving !== activeTrigger) return
    if (pinnedTrigger === activeTrigger) return
    close()
  })

  document.addEventListener('click', event => {
    const trigger = closestBadge(event.target)
    if (!trigger) return
    event.preventDefault()
    event.stopPropagation()
    if (pinnedTrigger === trigger) {
      dismiss()
    } else {
      pinnedTrigger = trigger
      open(trigger)
    }
  })

  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && activeTrigger) {
      event.preventDefault()
      dismiss()
      return
    }
    if (event.key !== 'Enter' && event.key !== ' ') return
    const trigger = closestBadge(event.target)
    if (!trigger) return
    // Native <button> already fires click on Enter/Space; handle role="button" spans inside <a> tiles.
    if (trigger.tagName === 'BUTTON') return
    event.preventDefault()
    event.stopPropagation()
    if (pinnedTrigger === trigger) {
      dismiss()
    } else {
      pinnedTrigger = trigger
      open(trigger)
    }
  })

  const reposition = () => {
    if (!activeTrigger || popover.hidden) return
    if (!activeTrigger.isConnected) {
      dismiss()
      return
    }
    const rect = activeTrigger.getBoundingClientRect()
    if (rect.bottom < 0 || rect.top > window.innerHeight || rect.right < 0 || rect.left > window.innerWidth) {
      dismiss()
      return
    }
    positionPopover(popover, activeTrigger)
  }

  window.addEventListener('scroll', reposition, { capture: true, passive: true })
  window.addEventListener('resize', reposition, { passive: true })
}
