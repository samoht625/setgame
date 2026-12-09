// The site's button looks. Actions are buttons, never underlined text links:
// primary is a solid pill, secondary a quiet outlined pill and `quietButton`
// a third, borderless one for what sits under those two. `textButton` is a
// call to action next to a primary and a secondary: their label, their
// height and the full width, without a third pill drawn around it. `small`
// fits inline spots (retry notes, leaderboard errors) at the same shape.
export const primaryButton = 'min-h-11 rounded-full bg-neutral-900 px-4 text-sm font-medium text-white transition-colors hover:bg-neutral-700 disabled:opacity-50 dark:bg-neutral-100 dark:text-neutral-900 dark:hover:bg-neutral-300'
export const secondaryButton = 'min-h-11 rounded-full border border-neutral-300 px-4 text-sm font-medium text-neutral-700 transition-colors hover:bg-neutral-100 disabled:opacity-50 dark:border-neutral-500 dark:text-neutral-200 dark:hover:bg-neutral-800'
export const secondaryButtonSmall = 'inline-flex min-h-9 items-center justify-center rounded-full border border-neutral-300 bg-white px-3.5 text-xs font-medium text-neutral-700 transition-colors hover:bg-neutral-100 disabled:opacity-50 dark:border-neutral-500 dark:bg-neutral-900 dark:text-neutral-200 dark:hover:bg-neutral-800'
export const primaryButtonSmall = 'inline-flex min-h-9 items-center justify-center rounded-full bg-neutral-900 px-3.5 text-xs font-medium text-white transition-colors hover:bg-neutral-700 disabled:opacity-50 dark:bg-neutral-100 dark:text-neutral-900 dark:hover:bg-neutral-300'
export const quietButton = 'inline-flex min-h-9 cursor-pointer items-center justify-center rounded-full px-3 text-xs font-medium text-neutral-600 transition-colors hover:bg-neutral-100 hover:text-neutral-900 disabled:cursor-default disabled:opacity-60 dark:text-neutral-300 dark:hover:bg-neutral-800 dark:hover:text-neutral-100'
export const textButton = 'inline-flex min-h-11 w-full cursor-pointer items-center justify-center gap-2 rounded-full px-3 max-[359px]:px-0 text-sm font-medium text-neutral-900 transition-colors hover:bg-neutral-100 disabled:cursor-default disabled:opacity-60 dark:text-neutral-100 dark:hover:bg-neutral-800'
