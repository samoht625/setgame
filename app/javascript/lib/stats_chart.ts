type ModeKey = 'practice' | 'daily' | 'puzzle'

type ModeRow = { label: string; css: ModeKey; count: number }

const MODE_ROWS: ReadonlyArray<{ key: ModeKey; label: string }> = [
  { key: 'practice', label: 'Practice' },
  { key: 'daily', label: 'Daily Deal' },
  { key: 'puzzle', label: 'Puzzle' }
]

const VIEWPORT_PAD = 8
const CARD_PAD = 8
const TIP_GAP = 8
const ARROW_INSET = 12

function formatCount(n: number): string {
  return n.toLocaleString('en-US')
}

function pluralize(n: number, noun: string): string {
  return `${formatCount(n)} ${n === 1 ? noun : `${noun}s`}`
}

function modeLabel(mode: ModeKey): string {
  switch (mode) {
    case 'practice':
      return 'Practice'
    case 'daily':
      return 'Daily Deal'
    case 'puzzle':
      return 'Puzzle'
    default: {
      const exhaustive: never = mode
      return exhaustive
    }
  }
}

function parseModeKey(value: string | undefined): ModeKey | null {
  if (value === 'practice' || value === 'daily' || value === 'puzzle') return value
  return null
}

function barCount(bar: HTMLElement, filter: ModeKey | null): number {
  if (filter) return Number(bar.dataset[filter] ?? 0)
  return Number(bar.dataset.count ?? 0)
}

function barShortDate(bar: HTMLElement): string {
  if (bar.dataset.date) return bar.dataset.date
  const day = bar.dataset.day ?? ''
  const comma = day.indexOf(', ')
  return comma >= 0 ? day.slice(comma + 2) : day
}

function barHeightPercent(count: number, max: number): string {
  if (count <= 0 || max <= 0) return '0%'
  const pct = Math.max(Math.round((count * 1000) / max) / 10, 2)
  return `${pct}%`
}

function modeFromSegment(days: HTMLElement, target: EventTarget | null): ModeKey | null {
  const seg = target instanceof Element ? target.closest<HTMLElement>('i.stack > b') : null
  if (!seg || !days.contains(seg)) return null
  const fromData = parseModeKey(seg.dataset.mode)
  if (fromData) return fromData
  for (const mode of MODE_ROWS) {
    if (seg.classList.contains(mode.key)) return mode.key
  }
  return null
}

function readModeRows(bar: HTMLElement): ModeRow[] | null {
  if (bar.dataset.practice === undefined) return null
  const rows: ModeRow[] = []
  for (const mode of MODE_ROWS) {
    const count = Number(bar.dataset[mode.key] ?? 0)
    if (count > 0) rows.push({ label: mode.label, css: mode.key, count })
  }
  return rows
}

function renderTooltip(tip: HTMLElement, bar: HTMLElement, noun: string, filter: ModeKey | null): void {
  const dayLabel = bar.dataset.day ?? ''

  const head = document.createElement('div')
  head.className = 'day-tip-head'

  const dateEl = document.createElement('span')
  dateEl.className = 'day-tip-date'
  dateEl.textContent = dayLabel

  const totalEl = document.createElement('strong')
  totalEl.className = 'day-tip-total'

  if (filter) {
    const count = barCount(bar, filter)
    const dot = document.createElement('i')
    dot.className = `day-tip-dot ${filter}`
    dot.setAttribute('aria-hidden', 'true')
    totalEl.append(dot, `${formatCount(count)} ${modeLabel(filter)} ${count === 1 ? noun : `${noun}s`}`)
    head.append(dateEl, totalEl)
    tip.replaceChildren(head)
    return
  }

  const total = Number(bar.dataset.count ?? 0)
  const modeRows = readModeRows(bar)
  if (modeRows === null && total > 0) {
    const dot = document.createElement('i')
    dot.className = 'day-tip-dot players'
    dot.setAttribute('aria-hidden', 'true')
    totalEl.append(dot)
  }
  totalEl.append(pluralize(total, noun))

  head.append(dateEl, totalEl)

  if (modeRows && modeRows.length > 0) {
    const list = document.createElement('div')
    list.className = 'day-tip-rows'
    for (const row of modeRows) {
      const item = document.createElement('div')
      item.className = 'day-tip-row'

      const label = document.createElement('span')
      label.className = 'day-tip-label'
      const dot = document.createElement('i')
      dot.className = `day-tip-dot ${row.css}`
      dot.setAttribute('aria-hidden', 'true')
      label.append(dot, row.label)

      const value = document.createElement('span')
      value.className = 'day-tip-val'
      value.textContent = formatCount(row.count)

      item.append(label, value)
      list.append(item)
    }
    tip.replaceChildren(head, list)
  } else {
    tip.replaceChildren(head)
  }
}

function positionTooltip(chart: HTMLElement, days: HTMLElement, tip: HTMLElement, bar: HTMLElement): void {
  // Reset offsets before measuring so shrink-to-fit isn't constrained by the previous left edge.
  tip.style.left = '0px'
  tip.style.top = '0px'

  const chartRect = chart.getBoundingClientRect()
  const daysRect = days.getBoundingClientRect()
  const barRect = bar.getBoundingClientRect()
  const fill = bar.firstElementChild as HTMLElement | null
  const fillRect = fill ? fill.getBoundingClientRect() : barRect

  const tipW = tip.offsetWidth
  const tipH = tip.offsetHeight
  const vw = document.documentElement.clientWidth
  const vh = window.innerHeight

  const anchorX = barRect.left + barRect.width / 2
  let vpLeft = anchorX - tipW / 2

  const minInCard = Math.max(VIEWPORT_PAD, chartRect.left + CARD_PAD)
  const maxInCard = Math.min(vw - VIEWPORT_PAD - tipW, chartRect.right - CARD_PAD - tipW)
  if (minInCard <= maxInCard) {
    vpLeft = Math.min(Math.max(vpLeft, minInCard), maxInCard)
  } else {
    const maxVpLeft = Math.max(VIEWPORT_PAD, vw - VIEWPORT_PAD - tipW)
    vpLeft = Math.min(Math.max(vpLeft, VIEWPORT_PAD), maxVpLeft)
  }

  const aboveTop = fillRect.top - tipH - TIP_GAP
  const belowTop = daysRect.bottom + TIP_GAP
  let vpTop: number
  let place: 'top' | 'bottom' | 'clamped'
  if (aboveTop >= VIEWPORT_PAD) {
    vpTop = aboveTop
    place = 'top'
  } else if (belowTop + tipH <= vh - VIEWPORT_PAD) {
    vpTop = belowTop
    place = 'bottom'
  } else {
    vpTop = Math.max(VIEWPORT_PAD, Math.min(vh - VIEWPORT_PAD - tipH, aboveTop))
    place = 'clamped'
  }

  const relLeft = vpLeft - chartRect.left - chart.clientLeft
  const relTop = vpTop - chartRect.top - chart.clientTop
  const minArrow = Math.min(ARROW_INSET, tipW / 2)
  const maxArrow = Math.max(minArrow, tipW - ARROW_INSET)
  const arrowX = Math.min(Math.max(anchorX - vpLeft, minArrow), maxArrow)

  tip.dataset.place = place
  tip.style.left = `${Math.round(relLeft)}px`
  tip.style.top = `${Math.round(relTop)}px`
  tip.style.setProperty('--arrow-x', `${Math.round(arrowX)}px`)
}

function barFromPointer(days: HTMLElement, bars: HTMLElement[], target: EventTarget | null, clientX: number): HTMLElement | null {
  const hit = target instanceof Element ? target.closest<HTMLElement>('[data-day]') : null
  if (hit && days.contains(hit)) return hit
  if (bars.length === 0) return null
  const rect = days.getBoundingClientRect()
  if (rect.width <= 0) return null
  const ratio = (clientX - rect.left) / rect.width
  const index = Math.max(0, Math.min(bars.length - 1, Math.floor(ratio * bars.length)))
  return bars[index] ?? null
}

/**
 * Interactive popover and mode filtering for the "Per day" bar charts on /stats:
 * hover and keyboard navigation on desktop, tap-to-inspect and tap-outside-to-dismiss on touch,
 * clamped to the card and viewport so edge days never clip off-screen, plus per-mode filtering
 * on the stacked Games chart via legend buttons or desktop bar-segment clicks.
 */
export function initStatsDayCharts(): void {
  const charts = Array.from(document.querySelectorAll<HTMLElement>('.daychart'))
  if (charts.length === 0) return

  let lastInput: 'keyboard' | 'pointer' = 'pointer'
  let lastPointerType = ''

  const controllers: Array<{
    days: HTMLElement
    dismiss: () => void
    dismissIfPinnedOutside: (target: EventTarget | null) => void
    reposition: () => void
  }> = []

  for (const chart of charts) {
    const days = chart.querySelector<HTMLElement>('.days')
    const tip = chart.querySelector<HTMLElement>('.day-tip')
    if (!days || !tip) continue

    const bars = Array.from(days.querySelectorAll<HTMLElement>('[data-day]'))
    if (bars.length === 0) continue

    const noun = days.dataset.noun ?? 'game'
    const isFilterable = bars[0]!.dataset.practice !== undefined
    const legendButtons = isFilterable
      ? Array.from(chart.querySelectorAll<HTMLButtonElement>('.legend-btn[data-mode]'))
      : []
    const peakEl = chart.querySelector<HTMLElement>('.chart-stats [data-stat="peak"]')
    const avgEl = chart.querySelector<HTMLElement>('.chart-stats [data-stat="avg"]')
    const initialDaysLabel = days.getAttribute('aria-label') ?? ''
    const initialBarLabels = bars.map(bar => bar.getAttribute('aria-label') ?? '')

    let activeFilter: ModeKey | null = null
    let activeBar: HTMLElement | null = null
    let pinnedBar: HTMLElement | null = null
    let focusedBar: HTMLElement | null = null
    let rovingBar: HTMLElement = bars.find(bar => bar.tabIndex === 0) ?? bars[bars.length - 1]!

    const setRoving = (bar: HTMLElement) => {
      if (rovingBar === bar) return
      rovingBar.tabIndex = -1
      bar.tabIndex = 0
      rovingBar = bar
    }

    const show = (bar: HTMLElement) => {
      if (activeBar && activeBar !== bar) {
        delete activeBar.dataset.active
        activeBar.removeAttribute('aria-describedby')
      }
      const changed = activeBar !== bar
      activeBar = bar
      bar.dataset.active = ''
      days.dataset.active = ''
      if (tip.id) bar.setAttribute('aria-describedby', tip.id)
      if (changed || tip.hidden) {
        renderTooltip(tip, bar, noun, activeFilter)
        tip.hidden = false
        positionTooltip(chart, days, tip, bar)
      }
    }

    const hide = () => {
      if (activeBar) {
        delete activeBar.dataset.active
        activeBar.removeAttribute('aria-describedby')
        activeBar = null
      }
      delete days.dataset.active
      tip.hidden = true
    }

    const dismiss = () => {
      pinnedBar = null
      focusedBar = null
      hide()
    }

    const applyFilter = (nextFilter: ModeKey | null) => {
      if (!isFilterable || activeFilter === nextFilter) return
      activeFilter = nextFilter

      if (activeFilter) {
        chart.dataset.filter = activeFilter
      } else {
        delete chart.dataset.filter
      }

      let maxCount = 0
      let peakBar: HTMLElement | null = null
      let totalSum = 0
      const counts = bars.map(bar => {
        const count = barCount(bar, activeFilter)
        totalSum += count
        if (count > maxCount) {
          maxCount = count
          peakBar = bar
        }
        return count
      })

      for (let i = 0; i < bars.length; i++) {
        const bar = bars[i]!
        const count = counts[i]!
        const fill = bar.firstElementChild as HTMLElement | null
        if (fill) fill.style.height = barHeightPercent(count, maxCount)
        if (activeFilter) {
          bar.setAttribute(
            'aria-label',
            `${bar.dataset.day ?? ''} · ${formatCount(count)} ${modeLabel(activeFilter)} ${count === 1 ? noun : `${noun}s`}`
          )
        } else {
          bar.setAttribute('aria-label', initialBarLabels[i]!)
        }
      }

      if (peakEl) {
        if (maxCount > 0 && peakBar) {
          const small = document.createElement('small')
          small.textContent = `on ${barShortDate(peakBar)}`
          peakEl.replaceChildren(`${formatCount(maxCount)} `, small)
        } else {
          const nil = document.createElement('span')
          nil.className = 'nil'
          nil.textContent = '–'
          peakEl.replaceChildren(nil)
        }
      }

      if (avgEl) {
        const avg = bars.length > 0 ? totalSum / bars.length : 0
        avgEl.textContent = avg > 0 && avg < 0.5 ? '<1' : formatCount(Math.round(avg))
      }

      if (activeFilter) {
        const firstDate = barShortDate(bars[0]!)
        const peakText = maxCount > 0 && peakBar
          ? `busiest ${formatCount(maxCount)} on ${barShortDate(peakBar)}`
          : 'none'
        days.setAttribute('aria-label', `${modeLabel(activeFilter)} ${noun}s per day, ${firstDate} to today; ${peakText}`)
      } else {
        days.setAttribute('aria-label', initialDaysLabel)
      }

      for (const btn of legendButtons) {
        const btnMode = btn.dataset.mode
        const pressed = activeFilter === null ? btnMode === 'all' : btnMode === activeFilter
        btn.setAttribute('aria-pressed', pressed ? 'true' : 'false')
      }

      if (activeBar && !tip.hidden) {
        renderTooltip(tip, activeBar, noun, activeFilter)
        positionTooltip(chart, days, tip, activeBar)
      }
    }

    const toggleFilter = (mode: ModeKey) => {
      applyFilter(activeFilter === mode ? null : mode)
    }

    for (const btn of legendButtons) {
      btn.addEventListener('click', () => {
        const raw = btn.dataset.mode
        if (raw === 'all') {
          applyFilter(null)
          return
        }
        const mode = parseModeKey(raw)
        if (mode) toggleFilter(mode)
      })
    }

    const focusBar = (bar: HTMLElement | undefined) => {
      if (!bar) return
      lastInput = 'keyboard'
      setRoving(bar)
      bar.focus()
      focusedBar = bar
      show(bar)
    }

    const handleHover = (event: PointerEvent) => {
      if (event.pointerType === 'touch') return
      const bar = barFromPointer(days, bars, event.target, event.clientX)
      if (bar) show(bar)
    }

    days.addEventListener('pointerover', handleHover)
    days.addEventListener('pointermove', handleHover)

    days.addEventListener('pointerleave', event => {
      if (event.pointerType === 'touch') return
      if (pinnedBar) {
        show(pinnedBar)
      } else if (focusedBar) {
        show(focusedBar)
      } else {
        hide()
      }
    })

    days.addEventListener('click', event => {
      const bar = barFromPointer(days, bars, event.target, event.clientX)
      if (!bar) return
      const isTouch = lastPointerType === 'touch'
        || (lastPointerType === '' && window.matchMedia?.('(hover: none)').matches === true)
      if (isTouch) {
        if (pinnedBar === bar) {
          pinnedBar = null
          hide()
        } else {
          pinnedBar = bar
          setRoving(bar)
          show(bar)
        }
        return
      }
      const segMode = isFilterable ? modeFromSegment(days, event.target) : null
      if (segMode) {
        toggleFilter(segMode)
        setRoving(bar)
        show(bar)
        return
      }
      setRoving(bar)
      show(bar)
    })

    days.addEventListener('focusin', event => {
      const bar = event.target instanceof Element ? event.target.closest<HTMLElement>('[data-day]') : null
      if (!bar || !days.contains(bar)) return
      setRoving(bar)
      if (lastInput === 'keyboard' || bar.matches(':focus-visible')) {
        focusedBar = bar
        show(bar)
      }
    })

    days.addEventListener('focusout', event => {
      const next = event.relatedTarget
      if (next instanceof Node && days.contains(next)) return
      focusedBar = null
      if (!pinnedBar && !days.matches(':hover')) hide()
    })

    days.addEventListener('keydown', event => {
      const bar = event.target instanceof Element ? event.target.closest<HTMLElement>('[data-day]') : null
      if (!bar || !days.contains(bar)) return
      const idx = bars.indexOf(bar)
      if (idx === -1) return

      switch (event.key) {
        case 'ArrowLeft':
          event.preventDefault()
          focusBar(bars[Math.max(0, idx - 1)])
          break
        case 'ArrowRight':
          event.preventDefault()
          focusBar(bars[Math.min(bars.length - 1, idx + 1)])
          break
        case 'Home':
          event.preventDefault()
          focusBar(bars[0])
          break
        case 'End':
          event.preventDefault()
          focusBar(bars[bars.length - 1])
          break
        case 'Enter':
        case ' ':
          event.preventDefault()
          if (activeBar === bar) {
            focusedBar = null
            hide()
          } else {
            focusedBar = bar
            show(bar)
          }
          break
        case 'Escape':
          event.preventDefault()
          dismiss()
          break
      }
    })

    controllers.push({
      days,
      dismiss,
      dismissIfPinnedOutside: target => {
        if (!pinnedBar) return
        if (target instanceof Node && days.contains(target)) return
        dismiss()
      },
      reposition: () => {
        if (!activeBar || tip.hidden || days.offsetParent === null) return
        positionTooltip(chart, days, tip, activeBar)
      }
    })
  }

  if (controllers.length === 0) return

  document.addEventListener('pointerdown', event => {
    lastInput = 'pointer'
    lastPointerType = event.pointerType
    for (const controller of controllers) controller.dismissIfPinnedOutside(event.target)
  }, true)

  document.addEventListener('keydown', event => {
    if (event.key === 'Tab' || event.key === 'ArrowLeft' || event.key === 'ArrowRight' || event.key === 'Home' || event.key === 'End') {
      lastInput = 'keyboard'
    } else if (event.key === 'Escape') {
      for (const controller of controllers) controller.dismiss()
    }
  }, true)

  for (const input of document.querySelectorAll<HTMLInputElement>('input[name="activity"]')) {
    input.addEventListener('change', () => {
      for (const controller of controllers) controller.dismiss()
    })
  }

  window.addEventListener('resize', () => {
    for (const controller of controllers) controller.reposition()
  })
}
