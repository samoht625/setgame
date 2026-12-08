#!/usr/bin/env node
// Run with: node script/test_daily.cjs

const assert = require('node:assert/strict')
const { mkdtempSync, rmSync } = require('node:fs')
const { tmpdir } = require('node:os')
const path = require('node:path')
const { buildSync } = require('esbuild')

const root = path.resolve(__dirname, '..')
const temporary = mkdtempSync(path.join(tmpdir(), 'setgame-daily-'))

function check(name, fn) {
  fn()
  console.log(`  ok  ${name}`)
}

try {
  const bundle = path.join(temporary, 'daily.cjs')
  buildSync({
    entryPoints: [path.join(root, 'app/javascript/lib/daily.ts')],
    bundle: true,
    platform: 'node',
    format: 'cjs',
    outfile: bundle,
    logLevel: 'silent'
  })
  const { dailyDate, dailyDayLabel, dailyShareLink, ordinal, formatCountdown, dayClosed, archivedNumber, RESULTS_CUTOFF_MS, LATE_RUN_NOTE } = require(bundle)

  const archiveBundle = path.join(temporary, 'archive.cjs')
  buildSync({
    entryPoints: [path.join(root, 'app/javascript/lib/archive.ts')],
    bundle: true,
    platform: 'node',
    format: 'cjs',
    outfile: archiveBundle,
    logLevel: 'silent'
  })
  const archive = require(archiveBundle)

  const replayBundle = path.join(temporary, 'daily_replay.cjs')
  buildSync({
    stdin: {
      contents: "export * from './daily_replay'; export { startSoloDeal, applySoloClaim, isRoundOver } from './solo_deal'; export { isSet } from './rules'",
      resolveDir: path.join(root, 'app/javascript/lib'),
      loader: 'ts'
    },
    bundle: true,
    platform: 'node',
    format: 'cjs',
    outfile: replayBundle,
    logLevel: 'silent'
  })
  const replay = require(replayBundle)

  // Plays a deal out, taking the first (or last) set on the board each turn, one claim every gapMs.
  function playOut(seed, { last = false, gapMs = 3_000 } = {}) {
    const deal = replay.startSoloDeal(seed)
    const claims = []
    while (!replay.isRoundOver(deal)) {
      const sets = []
      const b = deal.board
      for (let i = 0; i < b.length; i++) for (let j = i + 1; j < b.length; j++) for (let k = j + 1; k < b.length; k++) {
        if (replay.isSet(b[i], b[j], b[k])) sets.push([b[i], b[j], b[k]].sort((x, y) => x - y))
      }
      const cards = last ? sets[sets.length - 1] : sets[0]
      replay.applySoloClaim(deal, cards)
      claims.push({ cards, t_ms: (claims.length + 1) * gapMs })
    }
    return { claims, finalBoard: [...deal.board] }
  }

  check('the client rolls the daily over at midnight Pacific, like the server', () => {
    assert.equal(dailyDate(new Date('2026-10-04T06:59:59Z')), '2026-10-03')
    assert.equal(dailyDate(new Date('2026-10-04T07:00:00Z')), '2026-10-04')
    assert.equal(dailyDate(new Date('2026-12-01T07:59:59Z')), '2026-11-30')
    assert.equal(dailyDate(new Date('2026-12-01T08:00:00Z')), '2026-12-01')
  })

  check('a moment is labelled with its Pacific day, whatever zone the reader is in', () => {
    // 11:30 PM Pacific on Nov 15 is already the 16th in UTC and further east; 12:30 AM is the 16th.
    assert.equal(dailyDayLabel(new Date('2026-11-16T07:30:00Z')), 'Nov 15')
    assert.equal(dailyDayLabel(new Date('2026-11-16T08:30:00Z')), 'Nov 16')
    // Daylight time: the day ends at 07:00 UTC, and the day the clocks go back is 25 hours long.
    assert.equal(dailyDayLabel(new Date('2026-11-01T06:30:00Z')), 'Oct 31')
    assert.equal(dailyDayLabel(new Date('2026-11-01T07:30:00Z')), 'Nov 1')
    assert.equal(dailyDayLabel(new Date('2026-11-02T07:30:00Z')), 'Nov 1')
    assert.equal(dailyDayLabel(new Date('2026-11-02T08:30:00Z')), 'Nov 2')
    for (const at of ['2026-11-16T07:30:00Z', '2026-11-01T06:30:00Z', '2027-03-14T09:30:00Z', '2027-07-04T06:59:59Z']) {
      const [year, month, day] = dailyDate(new Date(at)).split('-').map(Number)
      const sameDay = new Intl.DateTimeFormat('en-US', { timeZone: 'UTC', month: 'short', day: 'numeric' }).format(new Date(Date.UTC(year, month - 1, day)))
      assert.equal(dailyDayLabel(new Date(at)), sameDay, `${at} is labelled with the day dailyDate gives`)
    }
  })

  check('a day closes at 12:15 AM Pacific, like the server (DailyPuzzle.closed?), by the number in config/daily.json', () => {
    assert.equal(RESULTS_CUTOFF_MS, require(path.join(root, 'config/daily.json')).results_cutoff_minutes * 60_000)
    assert.equal(RESULTS_CUTOFF_MS, 15 * 60_000, 'the copy says 12:15 AM PT in words: change it with the cutoff')
    assert.match(LATE_RUN_NOTE, /12:15 AM PT/)
    // Nov 14 ends at 08:00 UTC on the 15th and closes at 08:15.
    assert.equal(dayClosed('2026-11-14', new Date('2026-11-15T07:59:59Z')), false, 'still today')
    assert.equal(dayClosed('2026-11-14', new Date('2026-11-15T08:00:01Z')), false, 'ended a second ago')
    assert.equal(dayClosed('2026-11-14', new Date('2026-11-15T08:14:59Z')), false)
    assert.equal(dayClosed('2026-11-14', new Date('2026-11-15T08:15:00Z')), true)
    assert.equal(dayClosed('2026-11-13', new Date('2026-11-15T08:14:59Z')), true)
    assert.equal(dayClosed('2026-11-15', new Date('2026-11-15T23:00:00Z')), false, 'today never is')
    assert.equal(dayClosed('2026-11-16', new Date('2026-11-15T23:00:00Z')), false)
    // In daylight time too: Oct 31 ends at 07:00 UTC, on the night the clocks go back, and closes at 07:15.
    assert.equal(dayClosed('2026-10-31', new Date('2026-11-01T07:14:59Z')), false)
    assert.equal(dayClosed('2026-10-31', new Date('2026-11-01T07:15:00Z')), true)
  })

  check('a day number has an archive page once that day has closed', () => {
    const noon = new Date('2026-11-15T20:00:00Z')
    assert.equal(archivedNumber(21, 22, noon), true, 'yesterday, closed since 12:15am')
    assert.equal(archivedNumber(1, 22, noon), true)
    assert.equal(archivedNumber(22, 22, noon), false, 'today')
    assert.equal(archivedNumber(23, 22, noon), false)
    assert.equal(archivedNumber(0, 22, noon), false)
    assert.equal(archivedNumber(1.5, 22, noon), false)
    const ended = new Date('2026-11-15T08:14:59Z')
    assert.equal(archivedNumber(21, 22, ended), false, 'yesterday, ended but not closed')
    assert.equal(archivedNumber(20, 22, ended), true)
    assert.equal(archivedNumber(21, 22, new Date('2026-11-15T08:15:00Z')), true)
  })

  check('an archive page’s day is read strictly, or not at all', () => {
    const puzzle = { kind: 'puzzle', number: 21, date: '2026-11-14', total: 3, times: [42000, 65000, 80000], cards: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12] }
    const deal = { kind: 'daily', number: 4, date: '2026-11-14', total: 0, times: [], seed: 123456789 }
    assert.deepEqual(archive.readArchiveDay(JSON.stringify(puzzle)), puzzle)
    assert.deepEqual(archive.readArchiveDay(JSON.stringify(deal)), deal)
    assert.equal(archive.dayKey(puzzle), 'puzzle:21')
    for (const broken of [undefined, '', 'null', '{', '[]', JSON.stringify({ ...puzzle, cards: [1, 2, 3] }), JSON.stringify({ ...puzzle, cards: undefined }),
      JSON.stringify({ ...puzzle, cards: [...puzzle.cards.slice(1), 82] }), JSON.stringify({ ...deal, seed: undefined }), JSON.stringify({ ...deal, kind: 'solo' }),
      JSON.stringify({ ...deal, times: ['fast'] }), JSON.stringify({ ...deal, number: '4' })]) {
      assert.equal(archive.readArchiveDay(broken), null, String(broken))
    }
  })

  check('a practice time is placed on the day’s leaderboard, behind anyone it ties', () => {
    const day = { kind: 'puzzle', number: 21, date: '2026-11-14', total: 3, times: [42000, 65000, 80000], cards: [] }
    assert.equal(archive.practicePlace(30000, day), 1)
    assert.equal(archive.practicePlace(42000, day), 2, 'a tie goes to whoever finished first')
    assert.equal(archive.practicePlace(70000, day), 3)
    assert.equal(archive.practicePlace(90000, day), 4, 'last, when the page lists every finisher')
    assert.equal(archive.practicePlace(90000, { ...day, total: 40 }), null, 'slower than every listed time, with more finishers unlisted')
    assert.equal(archive.practicePlace(70000, { ...day, total: 40 }), 3)
    assert.equal(archive.practicePlace(5000, { ...day, total: 0, times: [] }), 1)
  })

  const tiles = [['daily:43', '2026-11-14'], ['puzzle:21', '2026-11-14'], ['daily:42', '2026-11-13'], ['puzzle:20', '2026-11-13'], ['puzzle:19', '2026-11-12']]
    .map(([key, date]) => archive.readArchiveTile(key, date))

  check('an archive tile is read from its attributes, or not at all', () => {
    assert.deepEqual(archive.readArchiveTile('puzzle:21', '2026-11-14'), { key: 'puzzle:21', kind: 'puzzle', date: '2026-11-14' })
    assert.deepEqual(archive.readArchiveTile('daily:43', '2026-11-14'), { key: 'daily:43', kind: 'daily', date: '2026-11-14' })
    for (const [key, date] of [[undefined, '2026-11-14'], ['puzzle:21', undefined], ['puzzle:021', '2026-11-14'], ['puzzle:0', '2026-11-14'], ['solo:1', '2026-11-14'],
      ['puzzle:21 ', '2026-11-14'], ['puzzle', '2026-11-14'], ['puzzle:21', 'Nov 14'], ['puzzle:21', '2026-11-14T00:00']]) {
      assert.equal(archive.readArchiveTile(key, date), null, `${key} ${date}`)
    }
  })

  check('the server’s played days are read by day key, and anything else in the answer is left out', () => {
    assert.deepEqual(archive.readRankedTimes({ page: 1, daily: { 43: { elapsed_ms: 174000 } }, puzzle: { 21: { elapsed_ms: 51000 }, 20: { elapsed_ms: 54000 } } }),
      { 'daily:43': 174000, 'puzzle:21': 51000, 'puzzle:20': 54000 })
    assert.deepEqual(archive.readRankedTimes({ page: 1, daily: {}, puzzle: {} }), {})
    assert.deepEqual(archive.readRankedTimes({ daily: { 43: { elapsed_ms: '174000' }, 0: { elapsed_ms: 1 }, abc: { elapsed_ms: 1 }, 42: null, 41: { elapsed_ms: -5 } }, puzzle: [1, 2], solo: { 1: { elapsed_ms: 1 } } }), {})
    for (const broken of [null, undefined, 'played', 7, []]) assert.deepEqual(archive.readRankedTimes(broken), {})
  })

  check('a tile shows a ranked finish over practice, and calls a day unplayed only once the server has answered', () => {
    const nothing = { ranked: {}, practice: {}, running: null }
    const remembered = { ranked: { 'puzzle:20': 61000 }, practice: { 'daily:42': 241000, 'puzzle:21': 9000 }, running: 'puzzle:19' }
    const server = { 'daily:43': 174000, 'puzzle:21': 51000 }

    assert.deepEqual(archive.dayPlays(tiles, remembered, server), {
      'daily:43': { state: 'ranked', elapsedMs: 174000 },
      'puzzle:21': { state: 'ranked', elapsedMs: 51000 },
      'daily:42': { state: 'practice', elapsedMs: 241000 },
      'puzzle:20': { state: 'ranked', elapsedMs: 61000 },
      'puzzle:19': { state: 'running' }
    }, 'the day itself outranks practice; this browser’s ranked save counts too')

    assert.deepEqual(archive.dayPlays(tiles, nothing, server), {
      'daily:43': { state: 'ranked', elapsedMs: 174000 },
      'puzzle:21': { state: 'ranked', elapsedMs: 51000 },
      'daily:42': { state: 'unplayed' },
      'puzzle:20': { state: 'unplayed' },
      'puzzle:19': { state: 'unplayed' }
    })
    assert.deepEqual(archive.dayPlays(tiles, nothing, {}), Object.fromEntries(tiles.map(tile => [tile.key, { state: 'unplayed' }])), 'a player with no history')

    // Still asking, or the server couldn't be reached: only what this browser knows is shown.
    for (const unanswered of [undefined, null]) {
      assert.deepEqual(archive.dayPlays(tiles, nothing, unanswered), {})
      assert.deepEqual(archive.dayPlays(tiles, remembered, unanswered), {
        'puzzle:21': { state: 'practice', elapsedMs: 9000 },
        'daily:42': { state: 'practice', elapsedMs: 241000 },
        'puzzle:20': { state: 'ranked', elapsedMs: 61000 },
        'puzzle:19': { state: 'running' }
      })
    }
    assert.deepEqual(archive.dayPlays(tiles, { ...nothing, practice: { 'puzzle:21': 0 } }, {})['puzzle:21'], { state: 'practice', elapsedMs: 0 })
    assert.deepEqual(archive.dayPlays(tiles, { ...nothing, running: 'puzzle:7' }, {})['puzzle:19'], { state: 'unplayed' }, 'another day’s run')
  })

  check('what this browser remembers of the days comes from its saves, which are only read', () => {
    const store = new Map()
    const writes = []
    global.localStorage = {
      getItem: key => (store.has(key) ? store.get(key) : null),
      setItem: (key, value) => { writes.push(key); store.set(key, value) },
      removeItem: key => { writes.push(key); store.delete(key) }
    }
    try {
      assert.deepEqual(archive.rememberedPlays(tiles), { ranked: {}, practice: {}, running: null }, 'nothing saved')

      store.set('setgame_archive_v1', JSON.stringify({
        results: { 'daily:42': { elapsedMs: 241000, misses: 2, finishedAtMs: 1 }, 'puzzle:21': { elapsedMs: 9000, misses: 0, finishedAtMs: 1 }, 'puzzle:5': { elapsedMs: 1, misses: 0, finishedAtMs: 1 }, 'puzzle:20': { elapsedMs: 'fast' } },
        run: { kind: 'puzzle', day: 'puzzle:19', startedAtMs: 1, found: [], misses: 0, attempts: '' }
      }))
      store.set('setgame_puzzle_v1', JSON.stringify({ date: '2026-11-14', status: 'finished', elapsedMs: 51000, misses: 1, attempts: 'hhmhhhh' }))
      store.set('setgame_daily_v1', JSON.stringify({ ranked: { date: '2026-11-13', status: 'playing', elapsedMs: 0 } }))
      assert.deepEqual(archive.rememberedPlays(tiles), {
        ranked: { 'puzzle:21': 51000 },
        practice: { 'daily:42': 241000, 'puzzle:21': 9000 },
        running: 'puzzle:19'
      }, 'a finished ranked save for the tile’s date, practice results for the tiles’ days, and the unfinished practice run')

      store.set('setgame_daily_v1', JSON.stringify({ ranked: { date: '2026-11-13', status: 'finished', elapsedMs: 200000, misses: 0 } }))
      assert.deepEqual(archive.rememberedPlays(tiles).ranked, { 'puzzle:21': 51000, 'daily:42': 200000 })

      for (const broken of ['{', 'null', '[]', JSON.stringify({ results: 'none', run: 7 })]) {
        store.set('setgame_archive_v1', broken)
        store.set('setgame_puzzle_v1', broken)
        store.set('setgame_daily_v1', broken)
        assert.deepEqual(archive.rememberedPlays(tiles), { ranked: {}, practice: {}, running: null }, broken)
      }
      assert.deepEqual(writes, [], 'reading the saves changes none of them')
    } finally {
      delete global.localStorage
    }
  })

  check('a share has the number and time as text, and the link on its own', () => {
    assert.deepEqual(dailyShareLink({ number: 12, elapsedMs: 161_400 }),
      { title: 'Set Daily Deal #12', text: 'Set Daily Deal #12 · 2:41', url: 'https://setdaily.app/daily' })
    assert.deepEqual(dailyShareLink({ number: 1, elapsedMs: 59_999 }),
      { title: 'Set Daily Deal #1', text: 'Set Daily Deal #1 · 0:59', url: 'https://setdaily.app/daily' })
    assert.deepEqual(dailyShareLink({ number: 12, elapsedMs: 161_400, token: 'c-3gk0-abcdefghijkl' }),
      { title: 'Set Daily Deal #12', text: 'Set Daily Deal #12 · 2:41', url: 'https://setdaily.app/daily?r=c-3gk0-abcdefghijkl' })
  })

  check('ranks read as ordinals', () => {
    assert.deepEqual([1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 101, 111].map(ordinal),
      ['1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '23rd', '101st', '111th'])
  })

  check('the countdown rounds up and never reads zero', () => {
    assert.equal(formatCountdown(0), '1m')
    assert.equal(formatCountdown(59_000), '1m')
    assert.equal(formatCountdown(60_001), '2m')
    assert.equal(formatCountdown(60 * 60_000), '1h 0m')
    assert.equal(formatCountdown((7 * 60 + 5) * 60_000), '7h 5m')
  })

  check('a replay re-deals the seed and steps through the boards each player saw', () => {
    const seed = 424242
    const fast = playOut(seed)
    const slow = playOut(seed, { last: true, gapMs: 3_500 })
    const a = replay.replayBoards(seed, fast.claims)
    const b = replay.replayBoards(seed, slow.claims)
    assert.equal(a.length, fast.claims.length + 1)
    assert.deepEqual(a[0], replay.startSoloDeal(seed).board)
    assert.deepEqual(a[0], b[0], 'same deal, same opening board')
    assert.notDeepEqual(a[1], b[1], 'different sets found, different boards')
    assert.deepEqual(a[a.length - 1], fast.finalBoard)
    assert.deepEqual(b[b.length - 1], slow.finalBoard)
  })

  check('a claim that doesn’t fit the deal ends the replay there, without inventing boards', () => {
    const { claims } = playOut(7)
    const broken = [claims[0], { cards: [1, 2, 3], t_ms: 9_000 }, ...claims.slice(1)]
    assert.equal(replay.replayBoards(7, broken).length, 2)
  })

  check('a frame shows the set just found on its board, then the board after it', () => {
    const boards = [[1, 2, 3, 4], [5, 6, 7, 4], [8, 9, 10, 4]]
    const claims = [{ cards: [1, 2, 3], t_ms: 1_000 }, { cards: [5, 6, 7], t_ms: 2_000 }]
    assert.deepEqual(replay.frameAt(boards, claims, 999, 300), { board: boards[0], found: null, sets: 0 })
    assert.deepEqual(replay.frameAt(boards, claims, 1_000, 300), { board: boards[0], found: [1, 2, 3], sets: 1 })
    assert.deepEqual(replay.frameAt(boards, claims, 1_299, 300), { board: boards[0], found: [1, 2, 3], sets: 1 })
    assert.deepEqual(replay.frameAt(boards, claims, 1_300, 300), { board: boards[1], found: null, sets: 1 })
    assert.deepEqual(replay.frameAt(boards, claims, 60_000, 300), { board: boards[2], found: null, sets: 2 })
    // A replay cut short stays on its last real board.
    assert.deepEqual(replay.frameAt(boards.slice(0, 2), claims, 60_000, 300), { board: boards[1], found: null, sets: 1 })
  })

  check('the lead goes to whoever has more sets, then to whoever finished first', () => {
    const me = { times: [1_000, 2_000, 6_000], finishMs: 6_000 }
    const them = { times: [1_500, 1_800, 4_000, 5_000], finishMs: 7_000 }
    assert.equal(replay.setsBy(me.times, 1_999), 1)
    assert.equal(replay.setsBy(me.times, 2_000), 2)
    assert.equal(replay.leaderAt(me, them, 500), null)
    assert.equal(replay.leaderAt(me, them, 1_200), 'me')
    assert.equal(replay.leaderAt(me, them, 1_900), 'them')
    assert.equal(replay.leaderAt(me, them, 2_500), null)
    assert.equal(replay.leaderAt(me, them, 6_500), 'me', 'finished beats still playing')
    assert.equal(replay.leaderAt(me, them, 9_000), 'me', 'the earlier finish wins')
    assert.deepEqual(replay.leadSegments(me, them), [
      { from: 0, to: 1_000, leader: null },
      { from: 1_000, to: 1_500, leader: 'me' },
      { from: 1_500, to: 1_800, leader: null },
      { from: 1_800, to: 2_000, leader: 'them' },
      { from: 2_000, to: 4_000, leader: null },
      { from: 4_000, to: 6_000, leader: 'them' },
      { from: 6_000, to: 7_000, leader: 'me' }
    ])
  })

  check('replays offer 1×, 5× and 10×, at 5× unless a speed on offer was saved', () => {
    assert.deepEqual([...replay.REPLAY_SPEEDS], [1, 5, 10])
    assert.equal(replay.toReplaySpeed('10'), 10)
    assert.equal(replay.toReplaySpeed('1'), 1)
    assert.equal(replay.toReplaySpeed(null), 5)
    assert.equal(replay.toReplaySpeed('6'), 5)
    assert.equal(replay.toReplaySpeed('fast'), 5)
  })

  const sourceBundle = path.join(temporary, 'source.cjs')
  buildSync({
    entryPoints: [path.join(root, 'app/javascript/lib/source.ts')],
    bundle: true,
    platform: 'node',
    format: 'cjs',
    outfile: sourceBundle,
    logLevel: 'silent'
  })
  const { sourceOf, referrerSource } = require(sourceBundle)

  check('a first visit is put down to its ref tag, utm_source, shared link, referrer, or direct', () => {
    const at = (query, referrer = '') => sourceOf(new URL(`https://setdaily.app/${query}`), referrer)
    assert.equal(at('?ref=DIB2', 'https://www.reddit.com/'), 'ref:dib2')
    assert.equal(at('?utm_source=newsletter&r=abc'), 'utm:newsletter')
    assert.equal(at('daily?r=c-3gk0-abcdefghijkl'), 'share')
    assert.equal(at('', 'https://www.reddit.com/r/dataisbeautiful/'), 'reddit')
    assert.equal(at('', 'android-app://com.reddit.frontpage/'), 'reddit')
    assert.equal(at('', 'https://out.reddit.com/t3_x'), 'reddit')
    assert.equal(at('', 'https://en.wikipedia.org/'), 'wikipedia')
    assert.equal(at('', 'https://www.google.co.uk/'), 'google')
    assert.equal(at('', 'https://mail.google.com/'), 'gmail')
    assert.equal(at('', 'https://news.ycombinator.com/item?id=1'), 'news.ycombinator.com')
    assert.equal(at('', 'https://setdaily.app/stats'), 'direct')
    assert.equal(at(''), 'direct')
    // Tags that can't be stored as they are fall through to the next rule.
    assert.equal(at('?ref=<script>'), 'direct')
    assert.equal(at(`?ref=${'x'.repeat(41)}`), 'direct')
    assert.equal(referrerSource('not a url', 'setdaily.app'), null)
  })

  console.log('\nAll checks passed.')
} finally {
  rmSync(temporary, { recursive: true, force: true })
}
