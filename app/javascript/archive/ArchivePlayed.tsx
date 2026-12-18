import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { withTimeout } from '../lib/abort'
import {
  dayPlays,
  fetchArchivePage,
  fetchRankedTimes,
  readArchiveTile,
  rememberedPlays,
  type ArchiveTile,
  type DayPlay,
  type RankedTimes
} from '../lib/archive'
import { formatTime } from '../solitaire/time'

type Tile = ArchiveTile & { link: HTMLElement; slot: HTMLElement }
type PageEntry = { page: number; tiles: Tile[] }

/** The day tiles inside a container (archive/_rows.html.erb). */
function tilesIn(root: ParentNode): Tile[] {
  const tiles: Tile[] = []
  for (const link of root.querySelectorAll<HTMLElement>('[data-archive-tile]')) {
    const tile = readArchiveTile(link.dataset.archiveTile, link.dataset.archiveDate)
    const slot = link.querySelector<HTMLElement>('[data-archive-status]')
    if (tile && slot) tiles.push({ ...tile, link, slot })
  }
  return tiles
}

function rowDate(item: Element): string | null {
  return (item instanceof HTMLElement ? item.dataset.archiveRow : null)
    ?? item.querySelector('time')?.getAttribute('datetime')
    ?? null
}

function rowDatesIn(root: ParentNode): Set<string> {
  const dates = new Set<string>()
  for (const item of root.querySelectorAll('li')) {
    const date = rowDate(item)
    if (date) dates.add(date)
  }
  return dates
}

const TONES = {
  emerald: 'text-emerald-700 dark:text-emerald-300',
  amber: 'text-amber-800 dark:text-amber-300'
}

const Check: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 16 16" className="size-3.5 shrink-0" fill="none">
    <circle cx="8" cy="8" r="8" fill="currentColor" />
    <path d="M4.6 8.3l2.2 2.2 4.6-4.9" className="stroke-white dark:stroke-neutral-900" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
)

const Spinner: React.FC = () => (
  <svg aria-hidden="true" viewBox="0 0 16 16" className="size-3.5 animate-spin text-neutral-400 dark:text-neutral-500" fill="none">
    <circle cx="8" cy="8" r="6" stroke="currentColor" strokeWidth="2" className="opacity-25" />
    <path d="M14 8a6 6 0 0 0-6-6" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
  </svg>
)

const Arrow: React.FC = () => <span aria-hidden="true" className="ml-1">→</span>

/** The player's own time on a day, and whether it was the ranked run or practice. */
const Time: React.FC<{ tone: keyof typeof TONES; elapsedMs: number; label: string }> = ({ tone, elapsedMs, label }) => (
  <>
    <span className={`flex items-center gap-1 font-semibold tabular-nums md:text-sm ${TONES[tone]}`}>
      <Check />
      <span className="sr-only">Your time </span>
      {formatTime(elapsedMs)}
    </span>{' '}
    <span className={`font-medium ${TONES[tone]}`}>{label}</span>
  </>
)

const Status: React.FC<{ play: DayPlay }> = ({ play }) => {
  switch (play.state) {
    case 'ranked':
      return <Time tone="emerald" elapsedMs={play.elapsedMs} label="On the day" />
    case 'practice':
      return <Time tone="amber" elapsedMs={play.elapsedMs} label="Practice" />
    case 'running':
      return <span className={`font-semibold md:text-sm ${TONES.amber}`}>Resume<span className="sr-only"> practice</span><Arrow /></span>
    case 'unplayed':
      return <span className="font-semibold text-neutral-900 md:text-sm dark:text-neutral-100"><span className="sr-only">Not played. </span>Play<Arrow /></span>
    default: {
      const unknown: never = play
      throw new Error(`Unknown play: ${JSON.stringify(unknown)}`)
    }
  }
}

type ArchivePlayedProps = {
  list: HTMLElement
  footer: HTMLElement | null
  initialPage: number
  initialTotalPages: number
}

/**
 * Marks the days on /archive that this player has played and loads older
 * pages as the player scrolls toward the bottom of the list. The page HTML is
 * served the same to everyone; this adds each tile's own time (from the day
 * itself, or from practice in this browser) or an invitation to play.
 */
const ArchivePlayed: React.FC<ArchivePlayedProps> = ({ list, footer, initialPage, initialTotalPages }) => {
  const [pages, setPages] = useState<PageEntry[]>(() => [{ page: initialPage, tiles: tilesIn(list) }])
  const [refreshTick, setRefreshTick] = useState(0)
  // Per page: undefined until the server has answered; null when it couldn't be reached.
  const [serverByPage, setServerByPage] = useState<Record<number, RankedTimes | null | undefined>>({})
  const [nextPage, setNextPage] = useState(initialPage + 1)
  const [totalPages, setTotalPages] = useState(initialTotalPages)
  const [loading, setLoading] = useState(false)
  const [loadError, setLoadError] = useState(false)

  const seenDatesRef = useRef<Set<string> | null>(null)
  if (seenDatesRef.current === null) seenDatesRef.current = rowDatesIn(list)
  const inFlightRef = useRef(false)
  const loadedPagesRef = useRef<Set<number>>(new Set([initialPage]))
  const sentinelRef = useRef<HTMLDivElement | null>(null)
  const mountedRef = useRef(true)
  const activeControllersRef = useRef<Set<AbortController>>(new Set())

  const fetchPlayedForPage = useCallback((page: number) => {
    const request = new AbortController()
    activeControllersRef.current.add(request)
    const { signal, cleanup } = withTimeout(8000, request.signal)
    fetchRankedTimes(page, signal)
      .then(times => {
        if (!request.signal.aborted && mountedRef.current) {
          setServerByPage(prev => ({ ...prev, [page]: times }))
        }
      })
      .catch(() => {
        if (!request.signal.aborted && mountedRef.current) {
          setServerByPage(prev => ({ ...prev, [page]: null }))
        }
      })
      .finally(() => {
        cleanup()
        activeControllersRef.current.delete(request)
      })
  }, [])

  useEffect(() => {
    mountedRef.current = true
    fetchPlayedForPage(initialPage)
    return () => {
      mountedRef.current = false
      for (const controller of activeControllersRef.current) controller.abort()
      activeControllersRef.current.clear()
    }
  }, [fetchPlayedForPage, initialPage])

  // A day practised in another tab, or before coming back to this page, shows without a reload.
  useEffect(() => {
    const refresh = () => setRefreshTick(tick => tick + 1)
    window.addEventListener('pageshow', refresh)
    window.addEventListener('focus', refresh)
    window.addEventListener('storage', refresh)
    return () => {
      window.removeEventListener('pageshow', refresh)
      window.removeEventListener('focus', refresh)
      window.removeEventListener('storage', refresh)
    }
  }, [])

  const hasMore = nextPage <= totalPages

  const loadNextPage = useCallback(() => {
    if (inFlightRef.current || nextPage > totalPages || loadedPagesRef.current.has(nextPage)) return
    const pageToLoad = nextPage
    inFlightRef.current = true
    setLoading(true)
    setLoadError(false)

    const request = new AbortController()
    activeControllersRef.current.add(request)
    const { signal, cleanup } = withTimeout(10000, request.signal)

    fetchArchivePage(pageToLoad, signal)
      .then(result => {
        if (request.signal.aborted || !mountedRef.current) return
        if (!result) {
          setTotalPages(pageToLoad - 1)
          return
        }

        const template = document.createElement('template')
        template.innerHTML = result.html
        const fragment = document.createDocumentFragment()
        const appendedTiles: Tile[] = []
        let addedRows = 0

        for (const node of Array.from(template.content.children)) {
          if (!(node instanceof HTMLElement) || node.tagName !== 'LI') continue
          const date = rowDate(node)
          if (date && seenDatesRef.current!.has(date)) continue
          if (date) seenDatesRef.current!.add(date)
          appendedTiles.push(...tilesIn(node))
          fragment.appendChild(node)
          addedRows += 1
        }

        if (addedRows > 0) {
          list.appendChild(fragment)
          loadedPagesRef.current.add(pageToLoad)
          setPages(prev => [...prev, { page: pageToLoad, tiles: appendedTiles }])
          fetchPlayedForPage(pageToLoad)
        }

        const updatedTotal = result.totalPages ?? totalPages
        setTotalPages(addedRows === 0 ? pageToLoad : updatedTotal)
        setNextPage(pageToLoad + 1)
      })
      .catch(() => {
        if (!request.signal.aborted && mountedRef.current) {
          setLoadError(true)
        }
      })
      .finally(() => {
        cleanup()
        activeControllersRef.current.delete(request)
        inFlightRef.current = false
        if (mountedRef.current) setLoading(false)
      })
  }, [fetchPlayedForPage, list, nextPage, totalPages])

  useEffect(() => {
    if (!hasMore || loading || loadError || !footer) return
    const sentinel = sentinelRef.current
    if (!sentinel || typeof IntersectionObserver === 'undefined') return

    const observer = new IntersectionObserver(
      entries => {
        if (entries.some(entry => entry.isIntersecting)) {
          loadNextPage()
        }
      },
      { rootMargin: '250px 0px' }
    )
    observer.observe(sentinel)
    return () => observer.disconnect()
  }, [footer, hasMore, loadError, loading, loadNextPage])

  const allTiles = useMemo(() => pages.flatMap(entry => entry.tiles), [pages])
  const remembered = useMemo(() => rememberedPlays(allTiles), [allTiles, refreshTick])

  const playsByKey = useMemo(() => {
    const merged: Record<string, DayPlay | undefined> = {}
    for (const entry of pages) {
      Object.assign(merged, dayPlays(entry.tiles, remembered, serverByPage[entry.page]))
    }
    return merged
  }, [pages, remembered, serverByPage])

  useLayoutEffect(() => {
    for (const tile of allTiles) {
      const play = playsByKey[tile.key]
      if (play) tile.link.dataset.played = play.state
      else delete tile.link.dataset.played
    }
  }, [allTiles, playsByKey])

  return (
    <>
      {allTiles.map(tile => {
        const play = playsByKey[tile.key]
        return play ? createPortal(<Status play={play} />, tile.slot, tile.key) : null
      })}
      {footer && (hasMore || loading || loadError) && createPortal(
        <div className="mt-4 flex min-h-8 flex-col items-center justify-center">
          {hasMore && <div ref={sentinelRef} data-archive-sentinel aria-hidden="true" className="h-px w-full" />}
          {loading && (
            <p role="status" data-archive-loading className="flex items-center gap-2 text-xs text-neutral-500 dark:text-neutral-400">
              <Spinner />
              Loading older days…
            </p>
          )}
          {loadError && !loading && (
            <div role="status" className="flex items-center gap-3 text-xs text-neutral-600 dark:text-neutral-300">
              <span>Couldn’t load older days.</span>
              <button
                type="button"
                onClick={loadNextPage}
                className="inline-flex min-h-8 items-center justify-center rounded-full border border-neutral-300 bg-white px-3 text-xs font-medium text-neutral-700 transition-colors hover:bg-neutral-100 dark:border-neutral-500 dark:bg-neutral-900 dark:text-neutral-200 dark:hover:bg-neutral-800"
              >
                Try again
              </button>
            </div>
          )}
        </div>,
        footer
      )}
    </>
  )
}

export default ArchivePlayed
