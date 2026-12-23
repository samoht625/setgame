import { useEffect, useState } from 'react'
import { getReminder, onReminderChange, subscribeReminderSync, type ReminderSetting } from '../lib/reminder'

/** The signed-in account's reminder setting, kept current as it's changed or synced from the server. */
export function useReminder(): ReminderSetting | null {
  const [setting, setSetting] = useState(getReminder)
  useEffect(() => {
    const stopChange = onReminderChange(setSetting)
    const stopSync = subscribeReminderSync()
    return () => {
      stopChange()
      stopSync()
    }
  }, [])
  return setting
}
