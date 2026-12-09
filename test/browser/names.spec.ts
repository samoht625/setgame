import { test, expect, type Page } from '@playwright/test'
import { isSet } from '../../app/javascript/lib/rules'
import { playAsNewPlayer, routeBootStatus } from './players'

const SAVE_KEY = 'setgame_daily_v1'
const PHONE = { width: 375, height: 740 }
let ME = ''

test.use({ viewport: PHONE })

function today() {
  const parts = new Intl.DateTimeFormat('en-US', { timeZone: 'America/Los_Angeles', year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date())
  const part = (type: string) => parts.find(p => p.type === type)!.value
  return `${part('year')}-${part('month')}-${part('day')}`
}

/** A fresh player for specs that really start today's daily (one try per player per day). */
async function asNewPlayer(page: Page) {
  await playAsNewPlayer(page)
}

async function asPlayer(page: Page, name?: string) {
  ME = await playAsNewPlayer(page)
  if (!name) return
  await page.addInitScript(({ id, name }) => {
    if (!sessionStorage.getItem('named')) {
      localStorage.setItem(`setgame_player_name:${id}`, name)
      sessionStorage.setItem('named', '1')
    }
  }, { id: ME, name })
}

const VIEWPORT = 'width=device-width,initial-scale=1,viewport-fit=cover'
const viewport = (page: Page) => page.locator('meta[name="viewport"]')

/** Everything that makes text look the way it does. */
const typeOf = (node: Element) => {
  const style = getComputedStyle(node)
  return {
    family: style.fontFamily, size: style.fontSize, weight: style.fontWeight, style: style.fontStyle, spacing: style.letterSpacing,
    lineHeight: style.lineHeight, color: style.color, features: style.fontFeatureSettings, transform: style.textTransform
  }
}

/** Where a field's text starts: inside its border and padding. */
const textLeft = (node: Element) => {
  const style = getComputedStyle(node)
  return node.getBoundingClientRect().left + parseFloat(style.borderLeftWidth) + parseFloat(style.paddingLeft)
}

const savedName = (page: Page) => page.evaluate(() => localStorage.getItem(`setgame_player_name:${localStorage.getItem('setgame_player_id')}`))

/** A finished, submitted run for today plus a made-up leaderboard where the player's row is Anonymous. */
async function finishedAnonymously(page: Page) {
  const date = today()
  let myName: string | null = null
  await routeBootStatus(page, 'daily', () => ({
    date,
    number: 12,
    next_at: new Date(Date.now() + 5 * 3600_000).toISOString(),
    total: 5,
    leaderboard: [
      { player_id: 'p1', display_name: 'Maya', elapsed_ms: 71_000, misses: 0, completed_at: new Date().toISOString() },
      { player_id: 'p2', display_name: 'Jonah', elapsed_ms: 84_000, misses: 1, completed_at: new Date().toISOString() },
      { player_id: ME, display_name: myName, elapsed_ms: 96_000, misses: 0, completed_at: new Date().toISOString() },
      { player_id: 'p3', display_name: null, elapsed_ms: 103_000, misses: 2, completed_at: new Date().toISOString() },
      { player_id: 'p4', display_name: 'Priya', elapsed_ms: 128_000, misses: 0, completed_at: new Date().toISOString() }
    ],
    me: { attempted: true, streak: 3, result: { display_name: myName, elapsed_ms: 96_000, misses: 0, rank: 3, total: 5, share_token: 'x' } }
  }))
  const renames: Array<Record<string, unknown>> = []
  let failNext = false
  await page.route('**/api/daily/name', async route => {
    const body = route.request().postDataJSON() as Record<string, unknown>
    renames.push(body)
    if (failNext) {
      failNext = false
      return route.fulfill({ status: 503, json: { error: 'down' } })
    }
    myName = String(body.display_name)
    return route.fulfill({ json: { ok: true, display_name: myName } })
  })
  await page.addInitScript(({ key, date }) => {
    localStorage.setItem(key, JSON.stringify({
      ranked: {
        date, number: 12, gameId: 'my-game', seed: 1, board: [1, 2, 4], deck: [], rngState: 0, status: 'finished',
        startedAtMs: Date.now() - 200_000, elapsedMs: 96_000, events: [{ type: 'claim', cards: [1, 2, 3], t_ms: 96_000 }], misses: 0, submission: 'submitted'
      }
    }))
  }, { key: SAVE_KEY, date })
  return { renames, failOnce: () => { failNext = true } }
}

async function cards(page: Page): Promise<number[]> {
  return page.locator('[data-card-id]').evaluateAll(nodes => nodes.map(node => Number(node.getAttribute('data-card-id'))))
}

function findSet(board: number[]): number[] {
  for (let i = 0; i < board.length; i++) for (let j = i + 1; j < board.length; j++) for (let k = j + 1; k < board.length; k++) {
    if (isSet(board[i]!, board[j]!, board[k]!)) return [board[i]!, board[j]!, board[k]!]
  }
  throw new Error('no set')
}

test('the daily intro doesn’t ask for a name', async ({ page }) => {
  await asNewPlayer(page)
  await page.goto('/daily')
  await expect(page.getByText('Same deal for everyone today.')).toBeVisible()
  await expect(page.getByRole('textbox')).toHaveCount(0)
  await page.getByRole('button', { name: 'Start', exact: true }).click()
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
})

test('after finishing as Anonymous, the name in the player’s own row is the way to add one, and saving renames today’s score', async ({ page }) => {
  await asPlayer(page)
  const api = await finishedAnonymously(page)
  await page.goto('/daily')
  const card = page.getByRole('region', { name: 'Daily Deal #12' })
  const add = card.getByRole('button', { name: 'Add your name', exact: true })
  await expect(add).toBeVisible()
  await expect(add).toBeInViewport({ ratio: 1 })
  // In the player's own row, where the name goes, and only there: the leaderboard stays one list of rows.
  const mine = card.locator('li[aria-current="true"]')
  await expect(mine.getByRole('button', { name: 'Add your name', exact: true })).toHaveCount(1)
  await expect(add).toHaveCount(1)
  await expect(add).toContainText('Anonymous')
  await expect(mine).toContainText('1:36')
  const rows = card.getByRole('list').getByRole('listitem')
  await expect(rows).toHaveCount(5)
  const tops = await rows.evaluateAll(nodes => nodes.map(node => node.getBoundingClientRect().top))
  const steps = tops.slice(1).map((top, index) => top - tops[index]!)
  expect(Math.max(...steps) - Math.min(...steps)).toBeLessThan(1)
  // The row as it is read, and a name in the row over it.
  const time = mine.locator('[data-time]')
  const rowBox = (await mine.boundingBox())!
  const timeBox = (await time.boundingBox())!
  const named = rows.first().locator('[data-name]')
  await expect(named).toHaveText('Maya')
  const nameType = await named.evaluate(typeOf)
  expect(nameType).toMatchObject({ size: '14px', weight: '500', lineHeight: '20px' })
  const nameLeft = await named.evaluate(node => node.getBoundingClientRect().left)

  // No field until it's tapped: no phone keyboard popping up over the result.
  await expect(card.getByRole('textbox', { name: 'Your name' })).toHaveCount(0)
  await add.click()
  const prompt = mine.getByRole('group', { name: 'Add your name to the leaderboard' })
  const input = prompt.getByRole('textbox', { name: 'Your name' })
  await expect(input).toBeFocused()
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true)

  // The name is edited in place: the field is in a name's own type, its text starts where a name's does
  // and sits on the row's line, and the row and its time stay exactly where they were.
  await input.fill('Sam')
  expect(await input.evaluate(typeOf)).toEqual(nameType)
  expect(await input.evaluate(textLeft)).toBeCloseTo(nameLeft, 1)
  expect(await mine.boundingBox()).toEqual(rowBox)
  expect(await time.boundingBox()).toEqual(timeBox)
  const inputBox = (await input.boundingBox())!
  expect(inputBox.y + inputBox.height / 2).toBeCloseTo(rowBox.y + rowBox.height / 2, 1)
  expect(inputBox.y).toBeGreaterThanOrEqual(rowBox.y)
  expect(inputBox.y + inputBox.height).toBeLessThanOrEqual(rowBox.y + rowBox.height)
  // Only an iPhone needs its zoom held off for a 14px field; everywhere else the page's zoom is left alone.
  await expect(viewport(page)).toHaveAttribute('content', VIEWPORT)

  // Escape puts the row back as it was, with the focus on the name.
  await input.fill('Nope')
  await input.press('Escape')
  await expect(card.getByRole('textbox', { name: 'Your name' })).toHaveCount(0)
  await expect(add).toBeFocused()
  await expect(mine).toContainText('1:36')
  await add.click()
  await expect(input).toBeFocused()
  await page.screenshot({ path: 'tmp/name-postfinish.png' })

  await expect(prompt.getByRole('button', { name: 'Save' })).toBeDisabled()
  await input.fill('<b>')
  await expect(prompt.getByText('Letters, numbers, spaces, _ and - only')).toBeVisible()
  // The note goes under the field: the row grows downwards, and the field and the time stay on their line.
  expect((await mine.boundingBox())!.y).toBe(rowBox.y)
  expect(await time.boundingBox()).toEqual(timeBox)
  expect((await input.boundingBox())!.y).toBe(inputBox.y)
  await expect(prompt.getByRole('button', { name: 'Save' })).toBeDisabled()
  await input.fill('Sam')

  // A failed save keeps the prompt open with a note.
  api.failOnce()
  await input.press('Enter')
  await expect(prompt.getByText('Couldn’t save. Try again.')).toBeVisible()
  expect(await savedName(page)).toBeNull()

  await prompt.getByRole('button', { name: 'Save' }).click()
  await expect(mine).toContainText('Sam')
  await expect(prompt).toHaveCount(0)
  // Saved, the name reads just as it did while it was typed.
  const saved = mine.locator('[data-name]')
  await expect(saved).toHaveText('Sam')
  expect(await saved.evaluate(typeOf)).toEqual(nameType)
  expect(await saved.evaluate(node => node.getBoundingClientRect().left)).toBeCloseTo(nameLeft, 1)
  expect(await mine.boundingBox()).toEqual(rowBox)
  expect(await time.boundingBox()).toEqual(timeBox)
  expect(api.renames).toEqual([{ game_id: 'my-game', display_name: 'Sam' }, { game_id: 'my-game', display_name: 'Sam' }])
  expect(await savedName(page)).toBe('Sam')
})

test.describe('on an iPhone', () => {
  test.use({
    userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1',
    hasTouch: true,
    isMobile: true
  })

  test('the 14px name field holds off the page’s zoom on focus while it is open, and only then', async ({ page }) => {
    await asPlayer(page)
    await finishedAnonymously(page)
    // The home screen sheet would cover the card.
    await page.addInitScript(() => localStorage.setItem('setgame_install_prompt_v1', JSON.stringify({ done: true })))
    await page.goto('/daily')
    const card = page.getByRole('region', { name: 'Daily Deal #12' })
    const add = card.getByRole('button', { name: 'Add your name', exact: true })
    await expect(add).toBeVisible()
    await expect(viewport(page)).toHaveAttribute('content', VIEWPORT)

    await add.tap()
    const input = card.getByRole('textbox', { name: 'Your name' })
    await expect(input).toBeFocused()
    expect(await input.evaluate(node => getComputedStyle(node).fontSize)).toBe('14px')
    await expect(viewport(page)).toHaveAttribute('content', `${VIEWPORT},maximum-scale=1`)

    await input.press('Escape')
    await expect(input).toHaveCount(0)
    await expect(viewport(page)).toHaveAttribute('content', VIEWPORT)

    await add.tap()
    await input.fill('Sam')
    await input.press('Enter')
    await expect(card.locator('li[aria-current="true"] [data-name]')).toHaveText('Sam')
    await expect(viewport(page)).toHaveAttribute('content', VIEWPORT)
  })
})

test('the header menu edits the name, and it also goes on today’s Anonymous score', async ({ page }) => {
  await asPlayer(page, 'Old')
  const api = await finishedAnonymously(page)
  await page.goto('/daily')
  await expect(page.getByRole('button', { name: 'Add your name', exact: true })).toBeVisible()
  await page.getByRole('button', { name: 'Menu', exact: true }).click()
  await page.getByRole('menuitem', { name: /^Your name/ }).click()
  const dialog = page.getByRole('dialog', { name: 'Your name' })
  await expect(dialog).toBeVisible()
  const input = dialog.getByRole('textbox', { name: 'Your name' })
  await expect(input).toHaveValue('Old')
  await input.fill('New Me')
  await dialog.getByRole('button', { name: 'Save' }).click()
  await expect(dialog).toBeHidden()
  expect(await savedName(page)).toBe('New Me')
  await expect.poll(() => api.renames).toEqual([{ game_id: 'my-game', display_name: 'New Me' }])
  await expect(page.locator('li[aria-current="true"]')).toContainText('New Me')
  await expect(page.getByRole('button', { name: 'Add your name', exact: true })).toHaveCount(0)
})

test('the menu name shows up at the multiplayer table right away', async ({ page }) => {
  await asPlayer(page)
  await page.goto('/m')
  await expect(page.getByText('Live', { exact: true })).toBeVisible()
  await page.getByRole('button', { name: 'Menu', exact: true }).click()
  await page.getByRole('menuitem', { name: /^Your name/ }).click()
  await page.getByRole('dialog', { name: 'Your name' }).getByRole('textbox', { name: 'Your name' }).fill('Table Name')
  await page.keyboard.press('Enter')
  await expect(page.getByRole('button', { name: /Table Name/ }).first()).toBeVisible()
})

test('end to end: finish the daily anonymously, then add a name that sticks on the leaderboard', async ({ page }) => {
  test.setTimeout(120_000)
  await asNewPlayer(page)
  await page.goto('/daily')
  await page.getByRole('button', { name: 'Start', exact: true }).click()
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
  // The server refuses runs under 30 seconds.
  await page.waitForTimeout(30_500)
  for (let turn = 0; turn < 30; turn++) {
    const run = await page.evaluate(key => JSON.parse(localStorage.getItem(key) || '{}').ranked, SAVE_KEY)
    if (run?.status === 'finished') break
    for (const id of findSet(await cards(page))) await page.locator(`[data-card-id="${id}"]`).click()
    await page.waitForTimeout(250)
  }
  // The player's row, in the top ten or below it.
  const card = page.getByRole('region', { name: /^Daily Deal #\d+$/ })
  const mine = card.locator('[aria-current="true"]')
  const prompt = card.getByRole('group', { name: 'Add your name to the leaderboard' })
  await card.getByRole('button', { name: 'Add your name', exact: true }).click()
  await prompt.getByRole('textbox', { name: 'Your name' }).fill('E2E Player')
  await prompt.getByRole('button', { name: 'Save' }).click()
  await expect(prompt).toHaveCount(0)
  await page.reload()
  await expect(mine).toBeVisible()
  await expect(prompt).toHaveCount(0)
  const status = await page.evaluate(async () => (await fetch('/api/daily', { headers: { 'X-Player-Id': localStorage.getItem('setgame_player_id')! } })).json())
  expect(status.me.result.display_name).toBe('E2E Player')
})
