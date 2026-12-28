import React from 'react'
import type { Submission } from '../hooks/useDailyGame'
import { secondaryButtonSmall } from '../lib/buttons'
import { LATE_RUN_NOTE } from '../lib/daily'

const SubmissionNote: React.FC<{ submission: Submission | undefined; onRetry: () => void }> = ({ submission, onRetry }) => {
  switch (submission) {
    case 'pending':
      return (
        <div className="mt-3 rounded-xl bg-amber-50 p-2.5 text-xs text-amber-900 dark:bg-amber-950/40 dark:text-amber-200">
          <p role="status">Your time is saved. Retry when you’re connected.</p>
          <button type="button" onClick={onRetry} className={`${secondaryButtonSmall} mt-2`}>
            Retry submission
          </button>
        </div>
      )
    case 'late':
      return <p role="status" data-late-run className="mt-2 text-balance text-xs text-neutral-600 dark:text-neutral-300">{LATE_RUN_NOTE}</p>
    case 'rejected':
      return <p role="status" className="mt-2 text-xs text-rose-700 dark:text-rose-300">This run couldn’t be verified, so it isn’t ranked.</p>
    case 'submitted':
    case undefined:
      return null
    default: {
      const unhandled: never = submission
      void unhandled
      return null
    }
  }
}

export default SubmissionNote
