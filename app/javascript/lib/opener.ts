/**
 * Where focus goes back to when a dialog closes: whatever had it, or, when
 * that is a menu about to close, the button that opened the menu.
 */
export function opener(): HTMLElement | null {
  const active = document.activeElement
  if (!(active instanceof HTMLElement) || active === document.body) return null
  const menu = active.closest('[role="menu"]')
  return menu?.id ? document.querySelector<HTMLElement>(`[aria-controls="${menu.id}"]`) : active
}
