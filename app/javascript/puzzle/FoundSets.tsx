import React from 'react'
import CardFace, { describeCard } from '../components/CardFace'
import type { PuzzleClaim } from '../lib/puzzle_api'
import { orderSetCards } from '../lib/rules'

const slotRow = 'flex gap-1.5 rounded-lg border p-1'
const miniCard = 'min-w-0 flex-1 overflow-hidden rounded-md border border-neutral-200 bg-white dark:border-neutral-500/50 dark:bg-[#f1f0ec]'

/**
 * The six slots for the Puzzle's sets, filled in as they're found. Each found
 * set is three real mini cards. They go under the board, matching its width:
 * a 2×3 grid on phones, 3×2 from tablets up, and one row on short landscape phones.
 */
const FoundSets: React.FC<{ found: PuzzleClaim[]; total: number; latestKey?: number }> = ({ found, total, latestKey }) => (
  <ol aria-label="Sets found" className="board-fit found-sets mx-auto mt-3 grid w-full grid-cols-2 gap-x-3 gap-y-2 sm:grid-cols-3">
    {Array.from({ length: total }, (_, index) => {
      const claim = found[index]
      if (!claim) {
        return (
          <li key={index} aria-hidden="true" className={`${slotRow} border-dashed border-neutral-300 dark:border-neutral-600`}>
            {[0, 1, 2].map(slot => <span key={slot} className="aspect-[258/167] min-w-0 flex-1 border border-transparent" />)}
          </li>
        )
      }
      const cards = orderSetCards(claim.cards)
      return (
        <li
          key={`${index}-${cards.join('-')}`}
          aria-label={cards.map(describeCard).join(', ')}
          data-found-set
          className={`${slotRow} border-transparent ${index === found.length - 1 && latestKey ? 'animate-card-in' : ''}`}
        >
          {cards.map(cardId => (
            <span key={cardId} className={miniCard}>
              <CardFace cardId={cardId} decorative className="block h-auto w-full" />
            </span>
          ))}
        </li>
      )
    })}
  </ol>
)

export default FoundSets
