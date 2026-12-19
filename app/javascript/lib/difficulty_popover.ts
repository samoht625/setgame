import { formatTime } from '../solitaire/time'
import type { DayDifficulty } from './solo_api'

const POPOVER_ID = 'difficulty-popover'
const VIEWPORT_MARGIN = 8
/** Between the pill and the popover: room for the arrow, and to clear the border of an archive tile. */
const GAP = 10
/** How near a corner of the popover its arrow may come. */
const ARROW_INSET = 16

type DifficultyMeta = {
  label: string
  /** How the day's times compare with the same game's past days. */
  pace: (games: string) => string
}

export function difficultyMeta(difficulty: DayDifficulty): DifficultyMeta {
  switch (difficulty) {
    case 'easy':
      return { label: 'Easy', pace: games => `Faster than most past ${games}` }
    case 'medium':
      return { label: 'Medium', pace: games => `Typical of past ${games}` }
    case 'hard':
      return { label: 'Hard', pace: games => `Slower than most past ${games}` }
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

function element<K extends keyof HTMLElementTagNameMap>(tag: K, className: string, text?: string): HTMLElementTagNameMap[K] {
  const el = document.createElement(tag)
  el.className = className
  if (text !== undefined) el.textContent = text
  return el
}

const MUTED = 'text-neutral-500 dark:text-neutral-400'

function buildRow(term: string, value: string): HTMLDivElement {
  const row = element('div', 'flex items-baseline justify-between gap-4')
  row.append(
    element('dt', MUTED, term),
    element('dd', 'font-semibold tabular-nums whitespace-nowrap', value)
  )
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

  // The rating and how many times it rests on, then what it means, then the times themselves.
  const meter = element('span', 'difficulty-meter')
  meter.dataset.level = difficulty
  meter.setAttribute('aria-hidden', 'true')
  const rating = element('span', 'flex items-baseline gap-1.5 text-[13px] font-semibold')
  rating.append(meter, meta.label)

  const head = element('div', 'flex items-baseline justify-between gap-4')
  head.append(rating, element('span', `tabular-nums whitespace-nowrap ${MUTED}`, `${count} ${count === 1 ? 'finisher' : 'finishers'}`))

  const pace = element('p', `mt-0.5 ${MUTED}`, meta.pace(modePlural(trigger.dataset.kind)))

  const list = element('dl', 'mt-2 space-y-[3px] border-t border-neutral-200 pt-2 dark:border-neutral-700')
  list.append(buildRow('Best', formatTime(bestMs)))
  list.append(buildRow('Median', formatTime(medianMs)))
  if (p25Ms !== null && p75Ms !== null) {
    list.append(buildRow('Middle half (Q1–Q3)', `${formatTime(p25Ms)}–${formatTime(p75Ms)}`))
  }

  popover.replaceChildren(head, pace, list)
  return true
}

/**
 * Under the pill, so the day it belongs to (the tile's title and times, or the
 * leaderboard's heading) stays readable above it; over the pill only when there
 * is no room below. Centred on the pill, moved sideways as far as it takes to
 * stay inside the viewport, with the arrow still over the pill's middle.
 */
function positionPopover(popover: HTMLElement, trigger: HTMLElement): void {
  // Measured at the corner, so the width it takes isn't squeezed by where it was last.
  popover.style.left = '0px'
  popover.style.top = '0px'

  const triggerRect = trigger.getBoundingClientRect()
  const width = popover.offsetWidth
  const height = popover.offsetHeight
  const vw = document.documentElement.clientWidth
  const vh = window.innerHeight

  const anchorX = triggerRect.left + triggerRect.width / 2
  const maxLeft = Math.max(VIEWPORT_MARGIN, vw - width - VIEWPORT_MARGIN)
  const left = Math.round(Math.min(Math.max(VIEWPORT_MARGIN, anchorX - width / 2), maxLeft))

  const belowTop = triggerRect.bottom + GAP
  const aboveTop = triggerRect.top - height - GAP
  let top: number
  let place: 'below' | 'above' | 'clamped'
  if (belowTop + height <= vh - VIEWPORT_MARGIN) {
    top = belowTop
    place = 'below'
  } else if (aboveTop >= VIEWPORT_MARGIN) {
    top = aboveTop
    place = 'above'
  } else {
    top = Math.max(VIEWPORT_MARGIN, Math.min(belowTop, vh - height - VIEWPORT_MARGIN))
    place = 'clamped'
  }

  const minArrow = Math.min(ARROW_INSET, width / 2)
  const arrowX = Math.min(Math.max(anchorX - left, minArrow), Math.max(minArrow, width - ARROW_INSET))

  popover.dataset.place = place
  popover.style.left = `${left}px`
  popover.style.top = `${Math.round(top)}px`
  popover.style.setProperty('--arrow-x', `${Math.round(arrowX)}px`)
}

function closestBadge(target: EventTarget | null): HTMLElement | null {
  return target instanceof Element ? target.closest<HTMLElement>('[data-difficulty-badge]') : null
}

let initialized = false

/**
 * Delegated popover for every [data-difficulty-badge] on the page — archive rows
 * (including infinite-scrolled pages), archived day pages, and live leaderboards.
 * Supports mouse hover, keyboard focus/Escape/Enter/Space, and touch tap without
 * triggering parent tile links, always clamped inside the viewport. The pill and
 * the popover are styled in application.tailwind.css (.difficulty-pill, .difficulty-popover).
 */
export function initDifficultyPopovers(): void {
  if (initialized || typeof document === 'undefined') return
  initialized = true

  const popover = document.createElement('div')
  popover.id = POPOVER_ID
  popover.setAttribute('role', 'tooltip')
  popover.hidden = true
  popover.className = 'difficulty-popover'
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
