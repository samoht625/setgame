import { test, expect, type Page } from '@playwright/test'

const SOLO_SAVE_KEY = 'setgame_solo_state_v2'

async function ready(page: Page) {
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
}

async function setSoloBoardSize(page: Page, size: number) {
  await page.evaluate(({ key, size }) => {
    const state = JSON.parse(localStorage.getItem(key)!)
    state.board = Array.from({ length: size }, (_, index) => index + 1)
    state.deck = Array.from({ length: 81 - size }, (_, index) => size + index + 1)
    localStorage.setItem(key, JSON.stringify(state))
  }, { key: SOLO_SAVE_KEY, size })
  await page.reload()
  await expect(page.locator('[data-card-id]')).toHaveCount(size)
  await ready(page)
}

const MOBILE_VIEWPORTS = [
  ['iPhone SE Safari', { width: 375, height: 553 }],
  ['iPhone 14/15/16 Safari', { width: 390, height: 664 }],
  ['iPhone Pro Max Safari', { width: 430, height: 735 }],
  ['iPhone Duo cover', { width: 430, height: 500 }],
  ['iPhone Duo 1-pane Safari', { width: 540, height: 600 }],
  ['iPhone Duo unfolded', { width: 640, height: 620 }],
  ['iPhone Duo wide unfolded', { width: 768, height: 680 }],
  ['iPhone landscape', { width: 844, height: 390 }]
] as const

for (const [label, viewport] of MOBILE_VIEWPORTS) {
  test(`${label} (${viewport.width}×${viewport.height}): header, HUD, and 12/15/18 cards fit without scrolling`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await page.setViewportSize(viewport)
    await page.goto('/practice')
    await ready(page)

    let firstCardBox12: { width: number; height: number } | null = null

    for (const size of [12, 15, 18]) {
      await setSoloBoardSize(page, size)
      const metrics = await page.evaluate(() => {
        const header = document.querySelector('header')!.getBoundingClientRect()
        const timer = document.querySelector('[role="timer"]')!.getBoundingClientRect()
        const cards = [...document.querySelectorAll('[data-card-id]')].map(el => el.getBoundingClientRect())
        const lastBottom = Math.max(...cards.map(c => c.bottom))
        const maxRight = Math.max(...cards.map(c => c.right))
        const minLeft = Math.min(...cards.map(c => c.left))
        return {
          innerWidth: window.innerWidth,
          innerHeight: window.innerHeight,
          scrollWidth: document.documentElement.scrollWidth,
          scrollHeight: document.documentElement.scrollHeight,
          headerTop: header.top,
          timerBottom: timer.bottom,
          firstTop: cards[0]!.top,
          firstWidth: cards[0]!.width,
          firstHeight: cards[0]!.height,
          lastBottom,
          minLeft,
          maxRight
        }
      })

      expect(metrics.scrollWidth, `${label} (${size} cards) horizontal overflow`).toBeLessThanOrEqual(metrics.innerWidth)
      expect(metrics.scrollHeight, `${label} (${size} cards) vertical overflow`).toBeLessThanOrEqual(metrics.innerHeight)
      expect(metrics.headerTop).toBeGreaterThanOrEqual(0)
      expect(metrics.timerBottom).toBeLessThanOrEqual(metrics.firstTop + 1)
      expect(metrics.minLeft).toBeGreaterThanOrEqual(0)
      expect(metrics.maxRight).toBeLessThanOrEqual(metrics.innerWidth + 0.5)
      expect(metrics.lastBottom, `${label} (${size} cards) bottom card fits in viewport`).toBeLessThanOrEqual(metrics.innerHeight)
      expect(metrics.firstHeight, `${label} (${size} cards) card stays readable`).toBeGreaterThanOrEqual(48)

      if (size === 12) {
        firstCardBox12 = { width: metrics.firstWidth, height: metrics.firstHeight }
      } else {
        // Card geometry stays steady as rows are dealt (12 -> 15 -> 18).
        expect(Math.abs(metrics.firstWidth - firstCardBox12!.width)).toBeLessThan(0.5)
        expect(Math.abs(metrics.firstHeight - firstCardBox12!.height)).toBeLessThan(0.5)
      }
    }
  })
}
