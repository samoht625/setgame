// Entry point for the pages outside the game (/stats, the blog, the archive), built by script/build_js.mjs.
import { createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { createPortal } from 'react-dom'
import SiteHeader from './components/SiteHeader'
import ErrorBoundary from './components/ErrorBoundary'
import ArchivePlay from './archive/ArchivePlay'
import ArchivePlayed from './archive/ArchivePlayed'
import { readArchiveDay } from './lib/archive'
import { captureFirstTouch } from './lib/source'
import { listenForInstall } from './lib/install'
import { initDifficultyPopovers } from './lib/difficulty_popover'
import { initStatsDayCharts } from './lib/stats_chart'
import { initSupportForm } from './lib/support_form'

listenForInstall()

// The page a #site-header says it is on, which the menu then leaves out.
const PAGES: Record<string, 'stats' | 'archive'> = { stats: 'stats', archive: 'archive' }

document.addEventListener('DOMContentLoaded', () => {
  captureFirstTouch()
  initDifficultyPopovers()
  initStatsDayCharts()
  initSupportForm()
  const headerElement = document.getElementById('site-header')
  if (!headerElement) return
  // A past day's page also gets that day to play again, where the page left room for it.
  const playElement = document.getElementById('archive-play')
  const day = playElement ? readArchiveDay(playElement.dataset.archive) : null
  // The archive's list of days gets the player's own plays marked on it and loads older days on scroll.
  const listElement = document.querySelector<HTMLElement>('[data-archive-page]')
  const footerElement = document.querySelector<HTMLElement>('[data-archive-footer]')
  const pageKey = headerElement.dataset.page
  createRoot(headerElement).render(
    createElement(
      ErrorBoundary,
      null,
      createElement(
        SiteHeader,
        { page: pageKey ? PAGES[pageKey] : undefined },
        day && playElement ? createPortal(createElement(ArchivePlay, { day }), playElement) : null,
        listElement
          ? createElement(ArchivePlayed, {
              list: listElement,
              footer: footerElement,
              initialPage: Number(listElement.dataset.archivePage) || 1,
              initialTotalPages: Number(listElement.dataset.archivePages) || 1
            })
          : null
      )
    )
  )
})
