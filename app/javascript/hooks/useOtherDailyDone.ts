import { useEffect, useState } from 'react'
import { fetchDailyDone, type DailyStatus } from '../lib/solo_api'
import { BOOT_FRESH_MS, isStatusFresh, knownStatus } from '../lib/boot'
import { RUN_SAVE_KEYS, type DailyKind } from '../lib/run_saves'

/**
 * Whether this player is done with the other daily game today, from the
 * server (so it's right for a signed-in player on any device). The Daily
 * Deal counts once its one try is used; the Puzzle once it's finished (an
 * unfinished Puzzle resumes). Rechecked when another tab saves that game
 * and, at most every 30 seconds, when this tab comes back into view. Null until known.
 */
const isDone = (kind: DailyKind, status: DailyStatus) =>
  kind === 'daily' ? status.me.attempted || Boolean(status.me.result) : Boolean(status.me.result)

export function useOtherDailyDone(other: DailyKind, enabled = true): boolean | null {
  // The latest status this page has (inlined or fetched) answers it on the first paint, so the card's next game doesn't swap.
  const [done, setDone] = useState<boolean | null>(() => {
    const status = knownStatus(other)
    return status ? isDone(other, status) : null
  })

  useEffect(() => {
    if (!enabled) return
    let controller: AbortController | null = null
    let checkedAt = 0
    const check = () => {
      checkedAt = Date.now()
      controller?.abort()
      controller = new AbortController()
      fetchDailyDone(other, controller.signal)
        .then(setDone)
        .catch(() => { /* keep what we had */ })
    }
    const reuse = () => {
      const fresh = isStatusFresh(other) ? knownStatus(other) : null
      if (fresh) setDone(isDone(other, fresh))
      return fresh !== null
    }
    const onStorage = (event: StorageEvent) => { if (event.key === RUN_SAVE_KEYS[other]) check() }
    const onVisible = () => {
      if (document.visibilityState !== 'visible' || Date.now() - checkedAt < BOOT_FRESH_MS) return
      if (!reuse()) check()
    }
    if (!reuse()) check()
    window.addEventListener('storage', onStorage)
    document.addEventListener('visibilitychange', onVisible)
    return () => {
      controller?.abort()
      window.removeEventListener('storage', onStorage)
      document.removeEventListener('visibilitychange', onVisible)
    }
  }, [other, enabled])

  return done
}

export const PRACTICE_LINK = { href: '/practice', label: 'Practice' }
