import { test, expect, type Page } from '@playwright/test'
import { isSet } from '../../app/javascript/lib/rules'

// In-app feedback: a quiet Feedback row in the header menu and a quiet button
// under a finished game, both opening one small dialog with a note and an
// optional email for a reply.

const SOLO_SAVE_KEY = 'setgame_solo_state_v2'
const NOTE = 'Love the Puzzle. An idea: show which set took me longest.'

// The dialog is named by its heading, which changes once the note is sent.
const dialog = (page: Page) => page.locator('[data-feedback-dialog]')
const note = (page: Page) => dialog(page).getByRole('textbox', { name: 'Your feedback' })
const send = (page: Page) => dialog(page).getByRole('button', { name: 'Send feedback', exact: true })

async function openFromMenu(page: Page) {
  await page.getByRole('button', { name: 'Menu', exact: true }).click()
  await page.getByRole('menuitem', { name: 'Feedback', exact: true }).click()
  await expect(page.getByRole('dialog', { name: 'Feedback', exact: true })).toBeVisible()
}

test('Feedback in the header menu keeps a draft, says what’s missing, sends the note and hands focus back', async ({ page }) => {
  await page.goto('/')
  await openFromMenu(page)
  await expect(note(page)).toBeFocused()

  // Nothing written yet: the note says so, and nothing is sent.
  let posts = 0
  page.on('request', request => { if (request.url().endsWith('/api/feedback')) posts++ })
  await send(page).click()
  await expect(dialog(page).getByRole('alert')).toHaveText('Write a note before sending.')
  await expect(note(page)).toHaveAttribute('aria-invalid', 'true')
  await expect(note(page)).toBeFocused()
  expect(posts).toBe(0)

  // Typing clears the error; Escape closes the dialog and focus is back on the menu's button.
  await note(page).fill(NOTE)
  await expect(dialog(page).getByRole('alert')).toHaveCount(0)
  await page.keyboard.press('Escape')
  await expect(dialog(page)).toBeHidden()
  await expect(page.getByRole('button', { name: 'Menu', exact: true })).toBeFocused()

  // The draft is still there, and Ctrl+Enter sends it from the email field too.
  await openFromMenu(page)
  await expect(note(page)).toHaveValue(NOTE)
  const email = dialog(page).getByRole('textbox', { name: 'Email for a reply (optional)' })
  await email.fill('rose@example.com')
  const [request] = await Promise.all([
    page.waitForRequest(req => req.url().endsWith('/api/feedback') && req.method() === 'POST'),
    email.press('Control+Enter')
  ])
  expect(request.postDataJSON()).toMatchObject({ message: NOTE, contact: 'rose@example.com', website: '', path: '/', mode: 'puzzle' })
  expect((await request.response())?.status()).toBe(201)

  // The confirmation names where a reply would go; Done has focus and closes it.
  await expect(dialog(page).getByRole('heading', { name: 'Thanks for the feedback' })).toBeVisible()
  await expect(dialog(page).getByText('rose@example.com')).toBeVisible()
  const done = dialog(page).getByRole('button', { name: 'Done', exact: true })
  await expect(done).toBeFocused()
  await page.keyboard.press('Enter')
  await expect(dialog(page)).toBeHidden()

  // A sent note isn't kept as a draft.
  await openFromMenu(page)
  await expect(note(page)).toHaveValue('')
})

test('a failed send says so under the form and keeps the note for another try', async ({ page }) => {
  await page.goto('/')
  await openFromMenu(page)
  await page.route('**/api/feedback', route => route.fulfill({ status: 429, json: { error: 'rate_limited' } }))
  await note(page).fill(NOTE)
  await send(page).click()
  await expect(dialog(page).getByRole('alert')).toHaveText('You’ve sent a few notes recently. Try again in a few minutes.')
  await expect(note(page)).toHaveValue(NOTE)
  await expect(note(page)).not.toHaveAttribute('aria-invalid', 'true')
  await expect(send(page)).toBeEnabled()
})

test('a finished Puzzle has a quiet Feedback button under its result card', async ({ page }) => {
  await page.goto('/')
  await page.getByRole('button', { name: 'Start', exact: true }).click()
  await expect(page.locator('[data-card-id]')).toHaveCount(12)
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
  const board = await page.locator('[data-card-id]').evaluateAll(nodes => nodes.map(node => Number(node.getAttribute('data-card-id'))))
  for (let i = 0; i < board.length; i++)
    for (let j = i + 1; j < board.length; j++)
      for (let k = j + 1; k < board.length; k++)
        if (isSet(board[i]!, board[j]!, board[k]!))
          for (const id of [board[i]!, board[j]!, board[k]!]) await page.locator(`[data-card-id="${id}"]`).click()

  const card = page.locator('[data-game-card="result"]')
  await expect(card).toBeVisible()
  const trigger = page.locator('[data-feedback-trigger]')
  await expect(trigger).toHaveText('Feedback')
  // Under the card, not in it, and smaller than the card's own buttons.
  expect((await trigger.boundingBox())!.y).toBeGreaterThanOrEqual((await card.boundingBox())!.y + (await card.boundingBox())!.height)
  expect((await trigger.boundingBox())!.height).toBeLessThan((await card.getByRole('button', { name: 'Share', exact: true }).boundingBox())!.height)

  await trigger.click()
  await expect(note(page)).toBeFocused()
  // A click outside closes it and focus returns to the button.
  await page.mouse.click(10, 10)
  await expect(dialog(page)).toBeHidden()
  await expect(trigger).toBeFocused()
})

test('Practice results offer Feedback, and closing it leaves the results open', async ({ page }) => {
  await page.goto('/practice')
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
  // One (unranked) set from the end.
  await page.evaluate(key => {
    const state = JSON.parse(localStorage.getItem(key)!)
    Object.assign(state, { board: [1, 2, 3], deck: [], events: [], recentClaims: [], status: 'playing', elapsedMs: 31000, startedAtMs: Date.now() - 31000, eligible: false })
    localStorage.setItem(key, JSON.stringify(state))
  }, SOLO_SAVE_KEY)
  await page.reload()
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
  for (const id of [1, 2, 3]) await page.locator(`[data-card-id="${id}"]`).click()

  const results = page.getByRole('dialog', { name: 'Round over' })
  await expect(results).toBeVisible()
  const trigger = results.locator('[data-feedback-trigger]')
  await trigger.click()
  await expect(note(page)).toBeFocused()
  await page.keyboard.press('Escape')
  await expect(dialog(page)).toBeHidden()
  await expect(results).toBeVisible()
  await expect(trigger).toBeFocused()
})

test.describe('on a phone', () => {
  test.use({ viewport: { width: 375, height: 667 }, isMobile: true, hasTouch: true })

  test('the dialog sits at the top, clear of the keyboard, and fits short screens', async ({ page }) => {
    await page.goto('/')
    await page.getByRole('button', { name: 'Menu', exact: true }).tap()
    await page.getByRole('menuitem', { name: 'Feedback', exact: true }).tap()
    await expect(note(page)).toBeFocused()

    // The whole form is in the top half or so, where a keyboard doesn't reach.
    await expect.poll(async () => (await dialog(page).boundingBox())!.y).toBeLessThanOrEqual(12)
    const box = (await dialog(page).boundingBox())!
    expect(box.y + box.height).toBeLessThanOrEqual(667 * 0.6)
    await expect(send(page)).toBeInViewport({ ratio: 1 })
    // Fields are 16px so iOS doesn't zoom in on focus, and what's tapped is at least 44px tall.
    expect(await note(page).evaluate(node => getComputedStyle(node).fontSize)).toBe('16px')
    expect((await send(page).boundingBox())!.height).toBeGreaterThanOrEqual(44)
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true)

    // A long note grows the field only so far; on a short screen the dialog scrolls inside itself and Send can be reached.
    await note(page).fill(Array.from({ length: 30 }, (_, line) => `Line ${line + 1} of a long note.`).join('\n'))
    await page.setViewportSize({ width: 320, height: 420 })
    const short = (await dialog(page).boundingBox())!
    expect(short.y + short.height).toBeLessThanOrEqual(420)
    await send(page).scrollIntoViewIfNeeded()
    await expect(send(page)).toBeInViewport({ ratio: 1 })
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true)
  })
})
