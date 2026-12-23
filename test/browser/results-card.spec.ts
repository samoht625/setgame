import { test, expect, type Page } from '@playwright/test'
import { isSet } from '../../app/javascript/lib/rules'

// The result card once today's Puzzle is finished: where the run stands right
// now, and under it the way to the day's final rank, which is the 12:15 AM PT
// results email, offered to those who don't get it yet. Yesterday's final
// result isn't on the card; its archive page has it, and the card links there.

type Account = 'on' | 'off' | null
type Yesterday = Record<string, unknown> | null

/** Today's Puzzle as the server has it for this browser, finished 4th of 12, for a signed-out or signed-in player. */
async function finishedPuzzle(page: Page, { account = null, yesterday = null }: { account?: Account; yesterday?: (number: number) => Yesterday } = {}) {
  let playerId = ''
  const finish = (status: Record<string, unknown>) => {
    const times = [22_000, 24_000, 27_000, 30_000, 33_000, 38_000, 41_000, 47_000, 52_000, 58_000, 64_000, 71_000]
    return {
      ...status,
      total: times.length,
      stats: { count: times.length, best_ms: 22_000, median_ms: 39_500, p25_ms: 29_250, p75_ms: 53_500, difficulty: 'hard' },
      leaderboard: times.map((elapsed_ms, index) => ({
        player_id: index === 3 ? playerId : `00000000-0000-4000-8000-0000000000${String(index).padStart(2, '0')}`,
        display_name: `Player ${index + 1}`, elapsed_ms, misses: 0, completed_at: new Date().toISOString(), replay: false
      })),
      me: {
        attempted: true,
        streak: 3,
        result: { display_name: 'Player 4', elapsed_ms: 30_000, misses: 0, rank: 4, total: times.length, share_token: 'tok', replay: false, streak: 3, marks: 'hhhhhh' },
        yesterday: yesterday ? yesterday(status.number as number) : null
      }
    }
  }
  await page.route(url => url.pathname === '/', async route => {
    if (route.request().resourceType() !== 'document') return route.fallback()
    const response = await route.fetch()
    let html = (await response.text()).replace(/(<script[^>]*id="setgame-boot"[^>]*>)([\s\S]*?)(<\/script>)/, (_, open: string, json: string, close: string) => {
      const boot = JSON.parse(json) as { player_id: string; puzzle: Record<string, unknown> }
      playerId = boot.player_id
      boot.puzzle = finish(boot.puzzle)
      return `${open}${JSON.stringify(boot)}${close}`
    })
    // Signed in as far as the page knows: the server's account meta tags, added to the page.
    if (account) html = html.replace('</head>', `<meta name="setgame-account" content="rose@example.com"><meta name="setgame-reminder" content="${account === 'on' ? '480' : 'off:480'}"></head>`)
    await route.fulfill({ response, body: html })
  })
  await page.route('**/api/puzzle', async route => {
    const response = await route.fetch()
    await route.fulfill({ response, json: finish(await response.json()) })
  })
  // The home screen sheet would cover the card on a phone.
  await page.addInitScript(() => localStorage.setItem('setgame_install_prompt_v1', JSON.stringify({ done: true })))
}

const card = (page: Page) => page.getByRole('region', { name: /^Puzzle #\d+$/ })

// What the card offers someone who doesn't get the results email: the 12:15 AM PT email and the missed-day reminders.
const INVITE = 'Email me my final rank & reminders'

/** A moment on today's Pacific date: `time` is HH:MM on the clock there, in standard or daylight time. */
function todayPacific(time: string): Date {
  const date = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Los_Angeles' }).format(new Date())
  const clock = new Intl.DateTimeFormat('en-GB', { timeZone: 'America/Los_Angeles', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
  const moments = ['-08:00', '-07:00'].map(offset => new Date(`${date}T${time}:00${offset}`))
  return moments.find(moment => clock.format(moment) === time) ?? moments[0]!
}

async function noOverflow(page: Page) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true)
}

test('today’s card says where the run stands now, and has yesterday’s final result as a link to its archive page', async ({ page }) => {
  const standing = (number: number) => ({
    kind: 'puzzle', date: '2026-01-01', number: number - 1, elapsed_ms: 47_000, rank: 7, total: 43, percentile: 17,
    median_ms: 135_000, best_ms: 29_000, streak: 2, marks: 'hhhhhh', share_token: 'tok'
  })
  await finishedPuzzle(page, { yesterday: standing })
  // Midday: yesterday closed hours ago, so its archive page is open.
  await page.clock.setFixedTime(todayPacific('12:00'))
  await page.goto('/')
  const results = card(page)
  await expect(results.getByText('0:30', { exact: true }).first()).toBeVisible()
  await expect(results.locator('[data-rank-status="live"]')).toHaveText('#4 of 12 so far today')
  await expect(results.locator('[data-streak]')).toHaveText('3 day streak')
  await expect(results.getByText(/pending/i)).toHaveCount(0)

  // Nothing of yesterday's result is on today's card: no rank, no times, no second share.
  await expect(results.getByText(/#7 of 43|2:15|Top 17%/)).toHaveCount(0)
  const badge = results.locator('[data-difficulty-badge="hard"]')
  await expect(badge).toHaveText('Hard')
  await badge.hover()
  const popover = page.locator('#difficulty-popover')
  await expect(popover).toBeVisible()
  await expect(popover).toContainText('Best0:22')
  await expect(popover).toContainText('Median0:39')
  await expect(popover).toContainText('Middle half (Q1–Q3)0:29–0:53')
  await expect(popover).toContainText('Hard12 finishers')
  await expect(popover).toContainText('Slower than most past Puzzles')
  const tipBox = await popover.boundingBox()
  const viewport = page.viewportSize()!
  expect(tipBox!.x).toBeGreaterThanOrEqual(8)
  expect(tipBox!.x + tipBox!.width).toBeLessThanOrEqual(viewport.width - 8)
  await badge.focus()
  await expect(popover).toBeVisible()
  await page.keyboard.press('Escape')
  await expect(popover).toBeHidden()
  await expect(results.getByRole('button', { name: /share/i })).toHaveCount(1)
  const number = Number((await results.locator('[data-card-title]').innerText()).replace(/\D/g, ''))
  const past = results.getByRole('navigation', { name: 'Past days' })
  await expect(past.getByRole('link', { name: 'Yesterday’s result', exact: true })).toHaveAttribute('href', `/puzzle/${number - 1}`)
  await expect(past.getByRole('link', { name: 'Play a past day', exact: true })).toHaveAttribute('href', '/archive')
  await expect(results.getByText(/^Next puzzle in /)).toBeVisible()

  // Until yesterday closes at 12:15 AM Pacific it has no archive page to link to.
  await page.clock.setFixedTime(todayPacific('00:14'))
  await page.reload()
  await expect(card(page).locator('[data-rank-status="live"]')).toBeVisible()
  await expect(card(page).getByRole('link', { name: 'Yesterday’s result' })).toHaveCount(0)
  await expect(card(page).getByRole('link', { name: 'Play a past day', exact: true })).toBeVisible()

  // From 12:15 AM, when the results email goes out, the page is there and the card links to it.
  await page.clock.setFixedTime(todayPacific('00:15'))
  await page.reload()
  await expect(card(page).getByRole('link', { name: 'Yesterday’s result', exact: true })).toHaveAttribute('href', `/puzzle/${number - 1}`)
})

test('a run finished after its day closed at 12:15 AM PT says why it isn’t ranked', async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem('setgame_install_prompt_v1', JSON.stringify({ done: true })))
  // What the server answers a finish that reaches it after the day's cutoff.
  await page.route('**/api/puzzle/games/*/finish', route => route.fulfill({ status: 422, json: { error: 'day_closed' } }))
  await page.goto('/')
  await page.getByRole('button', { name: 'Start', exact: true }).click()
  await expect(page.locator('[data-card-id]')).toHaveCount(12)
  await expect(page.locator('[data-card-id]').first()).toBeEnabled()
  const board = await page.locator('[data-card-id]').evaluateAll(nodes => nodes.map(node => Number(node.getAttribute('data-card-id'))))
  for (let i = 0; i < board.length; i++)
    for (let j = i + 1; j < board.length; j++)
      for (let k = j + 1; k < board.length; k++)
        if (isSet(board[i]!, board[j]!, board[k]!)) for (const id of [board[i]!, board[j]!, board[k]!]) await page.locator(`[data-card-id="${id}"]`).click()

  const note = page.locator('[data-late-run]')
  await expect(note).toHaveText('Finished after 12:15 AM PT, when the day’s results were final, so this run isn’t ranked.')
  await expect(page.getByText(/couldn’t be verified/)).toHaveCount(0)
  await expect(page.getByRole('button', { name: 'Retry submission' })).toHaveCount(0)
  // Its day is over: no rank to wait for and no email about one, and today's puzzle is a tap away.
  await expect(page.locator('[data-rank-status]')).toHaveCount(0)
  await expect(page.getByText(/Email me my final rank|so far today/)).toHaveCount(0)
  await expect(page.locator('[data-results-email], [data-email-capture]')).toHaveCount(0)
  await expect(page.getByRole('button', { name: 'Play today’s puzzle' })).toBeVisible()
  await noOverflow(page)
  await page.reload()
  await expect(page.locator('[data-late-run]')).toBeVisible()
  await expect(page.getByText(/Email me my final rank/)).toHaveCount(0)
})

test('a player who never played yesterday has no link to it', async ({ page }) => {
  await finishedPuzzle(page)
  await page.clock.setFixedTime(todayPacific('12:00'))
  await page.goto('/')
  await expect(card(page).locator('[data-rank-status="live"]')).toBeVisible()
  await expect(card(page).getByRole('link', { name: 'Yesterday’s result' })).toHaveCount(0)
})

test('signed out, the final rank is an invitation that opens one email field, and a sent link is remembered', async ({ page }) => {
  await finishedPuzzle(page)
  const requests: Record<string, unknown>[] = []
  let answer: { status: number; json: Record<string, unknown> } = { status: 200, json: { ok: true } }
  await page.route('**/api/sign_in', route => { requests.push(route.request().postDataJSON()); return route.fulfill(answer) })
  await page.goto('/')
  const results = card(page)
  const capture = results.locator('[data-email-capture]')

  // At rest it is one call to action under the rank, saying what is sent, in the buttons' own type with no
  // third pill drawn around it: no field, nothing to dismiss.
  const invite = capture.getByRole('button', { name: INVITE, exact: true })
  await expect(invite).toBeVisible()
  await expect(invite).toHaveText(INVITE)
  const share = results.getByRole('button', { name: 'Share', exact: true })
  const label = (node: Element) => { const style = getComputedStyle(node); return [style.fontFamily, style.fontSize, style.fontWeight, style.letterSpacing] }
  expect(await invite.evaluate(label)).toEqual(await share.evaluate(label))
  expect((await invite.boundingBox())!.height).toBe((await share.boundingBox())!.height)
  expect(await invite.evaluate(button => getComputedStyle(button).backgroundColor)).toBe('rgba(0, 0, 0, 0)')
  expect(await invite.evaluate(button => getComputedStyle(button).borderTopWidth)).toBe('0px')
  await expect(capture.getByRole('textbox')).toHaveCount(0)
  await expect(results.getByText('Results email is on')).toHaveCount(0)

  // Asked for: one field, focused, at a size iOS doesn't zoom the page for.
  await invite.click()
  const field = capture.getByRole('textbox', { name: 'Email', exact: true })
  await expect(field).toBeFocused()
  expect(await field.evaluate(input => parseFloat(getComputedStyle(input).fontSize))).toBeGreaterThanOrEqual(16)
  await expect(field).toHaveAttribute('data-1p-ignore', 'true')
  await expect(capture).toContainText('Your final rank, the median and the best time, emailed at 12:15 AM PT on days you play.')
  await expect(capture).toContainText('Plus a reminder if you miss a day. Unsubscribe anytime.')

  // A bad address is said next to the field, which keeps the focus.
  await field.fill('player@example')
  await field.press('Enter')
  await expect(capture.getByRole('alert')).toHaveText('That doesn’t look like an email.')
  await expect(field).toHaveAttribute('aria-invalid', 'true')
  await expect(field).toBeFocused()
  expect(requests).toEqual([])

  // Escape (or Not now) puts the invitation back, with the focus on it.
  await field.press('Escape')
  await expect(capture.getByRole('textbox')).toHaveCount(0)
  await expect(invite).toBeFocused()
  await invite.click()
  await expect(field).toHaveValue('player@example')
  await capture.getByRole('button', { name: 'Not now', exact: true }).click()
  await expect(invite).toBeFocused()

  // The server's refusal is said the same way, and the address is kept.
  await invite.click()
  await field.fill('player@example.com')
  answer = { status: 429, json: { error: 'rate_limited' } }
  await capture.getByRole('button', { name: 'Email me', exact: true }).click()
  await expect(capture.getByRole('alert')).toHaveText('Too many tries. Try again in a few minutes.')
  await expect(field).toHaveValue('player@example.com')

  answer = { status: 200, json: { ok: true } }
  await capture.getByRole('button', { name: 'Email me', exact: true }).click()
  await expect(capture.getByRole('status').filter({ hasText: 'Check your email' })).toBeVisible()
  await expect(capture).toContainText('Tap the link we sent to player@example.com to turn on your results email.')
  await expect(capture.getByRole('button', { name: /Resend in \d+s/ })).toBeDisabled()
  expect(requests.at(-1)).toMatchObject({ email: 'player@example.com', results_email: true, capture_source: 'finish', capture_kind: 'puzzle', return_to: '/' })

  // The card doesn't ask again while that link works, here or after a reload.
  await page.reload()
  await expect(card(page).locator('[data-email-capture]')).toContainText('Tap the link we sent to player@example.com')
  await expect(card(page).getByRole('button', { name: INVITE, exact: true })).toHaveCount(0)

  // A mistyped address can be put right.
  await card(page).getByRole('button', { name: 'Change email', exact: true }).click()
  const again = card(page).getByRole('textbox', { name: 'Email', exact: true })
  await expect(again).toBeFocused()
  await expect(again).toHaveValue('player@example.com')
  await page.reload()
  await expect(card(page).getByRole('button', { name: INVITE, exact: true })).toBeVisible()
})

test('a signed-in player with the results email on is asked nothing and told nothing: turning it off is in the menu', async ({ page }) => {
  await finishedPuzzle(page, { account: 'on' })
  await page.goto('/')
  const results = card(page)
  await expect(results.locator('[data-rank-status="live"]')).toHaveText('#4 of 12 so far today')
  await expect(results.getByRole('button', { name: 'Share', exact: true })).toBeVisible()
  await expect(results.locator('[data-results-email], [data-email-capture]')).toHaveCount(0)
  await expect(results.getByText(/email|12:15/i)).toHaveCount(0)
  await expect(results.getByRole('button', { name: /email|final rank|undo/i })).toHaveCount(0)
  // The stats sit straight over the buttons, with no row held open for a line that isn't there.
  const stats = (await results.locator('[data-rank-status="live"]').boundingBox())!
  const share = (await results.getByRole('button', { name: 'Share', exact: true }).boundingBox())!
  expect(share.y - (stats.y + stats.height)).toBeLessThan(24)

  await page.getByRole('button', { name: 'Menu' }).first().click()
  await expect(page.getByRole('menuitem', { name: /Results email/ })).toContainText('On')
})

test('a signed-in player who opted out is not shown a finish-card re-opt-in trap, and the menu dialog syncs live state and closes on save', async ({ page }) => {
  await finishedPuzzle(page, { account: 'off' })
  let serverEnabled = false
  const saves: Record<string, unknown>[] = []
  await page.route('**/api/reminder', route => {
    if (route.request().method() === 'GET') {
      return route.fulfill({ json: { enabled: serverEnabled, minutes: 480 } })
    }
    const body = route.request().postDataJSON() as { enabled: boolean; minutes: number }
    saves.push(body)
    serverEnabled = body.enabled
    return route.fulfill({ json: { enabled: body.enabled, minutes: body.minutes } })
  })
  await page.goto('/')
  const results = card(page)

  // Opted-out signed-in players are not shown the one-tap button above Share.
  await expect(results.locator('[data-results-email], [data-email-capture]')).toHaveCount(0)
  await expect(results.getByRole('button', { name: INVITE, exact: true })).toHaveCount(0)

  // Menu -> Results email lets them explicitly turn it on and closes the dialog on save.
  await page.getByRole('button', { name: 'Menu' }).first().click()
  await expect(page.getByRole('menuitem', { name: /Results email/ })).toContainText('Off')
  await page.getByRole('menuitem', { name: /Results email/ }).click()
  const dialog = page.getByRole('dialog', { name: /Results email/ })
  await expect(dialog.getByRole('button', { name: 'Turn on', exact: true })).toBeVisible()
  await dialog.getByRole('button', { name: 'Turn on', exact: true }).click()
  await expect(dialog).toBeHidden()
  await expect(page.getByText('Results email turned on')).toBeVisible()
  expect(saves.at(-1)).toMatchObject({ enabled: true, minutes: 480 })

  // Turning it off closes the dialog instead of swapping in a primary Turn on button in place.
  await page.getByRole('button', { name: 'Menu' }).first().click()
  await expect(page.getByRole('menuitem', { name: /Results email/ })).toContainText('On')
  await page.getByRole('menuitem', { name: /Results email/ }).click()
  await expect(dialog.getByRole('button', { name: 'Turn off', exact: true })).toBeVisible()
  await dialog.getByRole('button', { name: 'Turn off', exact: true }).click()
  await expect(dialog).toBeHidden()
  await expect(page.getByText('Results email turned off')).toBeVisible()
  expect(saves.at(-1)).toMatchObject({ enabled: false, minutes: 480 })

  // Out-of-band server change (e.g. email unsubscribe or another tab) syncs when the dialog opens.
  serverEnabled = true
  await page.getByRole('button', { name: 'Menu' }).first().click()
  await page.getByRole('menuitem', { name: /Results email/ }).click()
  await expect(dialog.getByRole('button', { name: 'Turn off', exact: true })).toBeVisible()
})

for (const [width, height] of [[390, 844], [320, 640]] as const) {
  test.describe(`on a ${width}px phone`, () => {
    test.use({ viewport: { width, height }, hasTouch: true, isMobile: true })

    test('the result, the invitation and its field fit, with Share still on screen', async ({ page }) => {
      await finishedPuzzle(page)
      await page.route('**/api/sign_in', route => route.fulfill({ json: { ok: true } }))
      await page.goto('/')
      const results = card(page)
      const share = results.getByRole('button', { name: 'Share', exact: true })
      const invite = results.getByRole('button', { name: INVITE, exact: true })
      await expect(invite).toBeVisible()
      // Its name is what it reads, on one line at either width, as tall as a button and as wide as the two under it.
      await expect(invite).toHaveAccessibleName(INVITE)
      const inviteBox = (await invite.boundingBox())!
      expect(inviteBox.height).toBe(44)
      expect(await invite.evaluate(button => {
        const range = document.createRange()
        range.selectNodeContents([...button.childNodes].find(node => node.nodeType === Node.TEXT_NODE)!)
        return range.getClientRects().length
      })).toBe(1)
      const shareBox = (await share.boundingBox())!
      const next = (await results.locator('a[href]').first().boundingBox())!
      expect(inviteBox.x).toBeCloseTo(shareBox.x, 0)
      expect(inviteBox.x + inviteBox.width).toBeCloseTo(next.x + next.width, 0)
      await noOverflow(page)
      await expect(share).toBeInViewport({ ratio: 1 })

      await invite.tap()
      const field = results.getByRole('textbox', { name: 'Email', exact: true })
      await expect(field).toBeVisible()
      const box = (await field.boundingBox())!
      expect(box.height).toBeGreaterThanOrEqual(44)
      expect(box.width).toBeGreaterThanOrEqual(140)
      await noOverflow(page)
      await expect(share).toBeInViewport({ ratio: 1 })

      await field.fill('a.rather.long.address.for.a.small.screen@example-mail.com')
      await results.getByRole('button', { name: 'Email me', exact: true }).tap()
      await expect(results.getByText('Check your email')).toBeVisible()
      await noOverflow(page)
      await expect(share).toBeInViewport({ ratio: 1 })
    })
  })
}
