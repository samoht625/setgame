/** An iPhone or iPad, in any browser: they are all WebKit there. */
export function isIos(): boolean {
  return /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
}

/**
 * iOS zooms the page in when a field whose text is under 16px takes focus,
 * and leaves it zoomed. A field that has to be smaller, because it is set in
 * the type of the text it edits, holds that off with `maximum-scale=1`: iOS
 * applies it to its own zoom and not to a pinch. Other browsers would stop
 * pinch zoom for it and don't zoom on focus anyway, so it is set on iOS only.
 * Returns the way to put the viewport back.
 */
export function holdFocusZoom(): () => void {
  const meta = document.querySelector<HTMLMetaElement>('meta[name="viewport"]')
  if (!meta || !isIos()) return () => {}
  const content = meta.content
  meta.content = `${content},maximum-scale=1`
  return () => { meta.content = content }
}
