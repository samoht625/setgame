// Entry point for the game pages, built by script/build_js.mjs.
import { createElement } from 'react'
import { createRoot } from 'react-dom/client'
import App from './components/App'
import ErrorBoundary from './components/ErrorBoundary'
import { captureFirstTouch } from './lib/source'
import { listenForInstall } from './lib/install'
import { initDifficultyPopovers } from './lib/difficulty_popover'

listenForInstall()

document.addEventListener('DOMContentLoaded', () => {
  captureFirstTouch()
  initDifficultyPopovers()
  // Every game route renders the same shell; the App decides which mode to show based on the current path.
  const rootElement = document.getElementById('root')
  if (rootElement) {
    createRoot(rootElement).render(createElement(ErrorBoundary, null, createElement(App)))
  }
})
