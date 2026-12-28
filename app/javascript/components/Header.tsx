import React, { useEffect, useRef, useState } from 'react'
import { PATHS, SITE_NAME, type GameMode } from '../lib/site'
import CardFace from './CardFace'
import { useSound } from './SoundProvider'
import { openHowToPlay } from '../rules/HowToPlay'
import { openNameDialog } from './NameDialog'
import { MenuButton } from './GameMenu'
import { openSignInDialog } from './SignInDialog'
import { openFeedbackDialog } from './FeedbackDialog'
import { signedInEmail, signInEnabled } from '../lib/player_id'
import { signOut } from '../lib/account'
import { openReminderDialog } from './ReminderDialog'
import { useReminder } from '../hooks/useReminder'
import { getSavedName, onNameChange } from '../lib/player_name'
import { useStreak } from '../hooks/useStreak'
import { useTwoCardMode } from '../hooks/useTwoCardMode'

interface HeaderProps {
  /** The game on screen; null on pages outside the game (/stats), where neither segment is selected. */
  mode: GameMode | null
  /** A page outside the game, left out of the menu. */
  page?: 'stats' | 'archive'
  onSwitchMode: (mode: GameMode) => void
  /** How many other people are in the multiplayer game right now (shown in the menu). */
  othersOnline?: number
}

const Header: React.FC<HeaderProps> = ({ mode, page, onSwitchMode, othersOnline = 0 }) => {
  const sound = useSound()
  const reminder = useReminder()
  const email = signedInEmail()
  const streak = useStreak()
  const [name, setName] = useState(getSavedName)
  useEffect(() => onNameChange(next => setName(next || null)), [])
  const twoCard = useTwoCardMode(name)
  const [showLogoSet, setShowLogoSet] = useState(false)
  const taps = useRef({ count: 0, lastAt: 0 })
  const logoTimeout = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => () => { if (logoTimeout.current) clearTimeout(logoTimeout.current) }, [])

  const tapLogo = () => {
    const now = Date.now()
    taps.current = { count: now - taps.current.lastAt < 2000 ? taps.current.count + 1 : 1, lastAt: now }
    if (taps.current.count < 3) return
    taps.current.count = 0
    setShowLogoSet(true)
    if (logoTimeout.current) clearTimeout(logoTimeout.current)
    logoTimeout.current = setTimeout(() => setShowLogoSet(false), 4000)
  }

  // Outside the game (/stats) the logo is a link home.
  const LogoTag = mode === null ? 'a' : 'button'

  // Practice and multiplayer live in the menu; the switch only shows one while you're in it.
  const secondary = mode === 'solo' || mode === 'multiplayer'

  // The logo is the site's name and three dots (or, once found, its little
  // set). Where a phone has no room for both, one stands for the logo: the
  // name beside a two-segment switch, and beside a third segment the name
  // too, down to the narrowest phones, which get the dots.
  const wordRoom = secondary ? (showLogoSet ? 'max-[460px]:hidden' : 'max-[360px]:hidden') : showLogoSet ? 'max-[360px]:hidden' : ''
  const dotsRoom = showLogoSet ? 'flex' : secondary ? 'flex min-[360px]:max-[460px]:hidden' : 'hidden min-[360px]:flex'

  // Real links, so a crawler (or a new tab) can follow them; a plain click switches in place.
  const follow = (event: React.MouseEvent<HTMLAnchorElement>, value: GameMode) => {
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    event.preventDefault()
    onSwitchMode(value)
  }

  const segment = (value: GameMode, label: string, narrowLabel?: string) => {
    const isActive = mode === value

    return (
      <a
        href={PATHS[value]}
        onClick={event => follow(event, value)}
        aria-current={isActive ? 'page' : undefined}
        draggable={false}
        className={`relative inline-flex min-h-8 items-center whitespace-nowrap rounded-full px-2.5 text-sm transition-colors sm:px-3 ${
          isActive
            ? 'bg-white font-medium text-neutral-900 shadow-sm dark:bg-neutral-700 dark:text-neutral-100'
            : 'text-neutral-600 hover:text-neutral-900 dark:text-neutral-300 dark:hover:text-white'
        }`}
      >
        {narrowLabel ? (
          <>
            <span aria-hidden="true" className="text-trim-caps min-[420px]:hidden">{narrowLabel}</span>
            <span className="text-trim-caps max-[420px]:sr-only">{label}</span>
          </>
        ) : <span className="text-trim-caps">{label}</span>}
      </a>
    )
  }

  // Everything in the row shares one centre line. Its text (the wordmark, the
  // switch's labels) is boxed by its capitals (text-trim-caps), so centring
  // the box centres the letters; in the font's own line box they sit a pixel
  // or so off the line, differently at each size.
  return (
    <header>
      <div className="mx-auto flex h-12 w-full max-w-screen-2xl items-center justify-between gap-1 px-3 md:px-6 lg:px-10">
        <LogoTag {...(mode === null ? { href: '/', 'aria-label': `${SITE_NAME} home` } : { type: 'button' as const, 'aria-label': `${SITE_NAME} logo`, onClick: tapLogo })} className="flex min-h-11 shrink-0 items-center gap-1 rounded-lg sm:gap-2">
          <span className={`text-trim-caps whitespace-nowrap text-base font-semibold tracking-tight ${wordRoom}`}>{SITE_NAME}</span>
          <span className={`h-6 w-11 items-center justify-center gap-1 ${dotsRoom}`} aria-hidden="true">
            {showLogoSet ? (
              <span data-logo-set className="flex w-full gap-0.5 animate-logo-reveal">
                {[1, 4, 7].map(cardId => <CardFace key={cardId} cardId={cardId} decorative className="h-auto min-w-0 flex-1 rounded-sm" />)}
              </span>
            ) : (
              <>
                <span className="h-1.5 w-1.5 rounded-full bg-red-500" />
                <span className="h-1.5 w-1.5 rounded-full bg-purple-600" />
                <span className="h-1.5 w-1.5 rounded-full bg-green-600" />
              </>
            )}
          </span>
          {showLogoSet && <span role="status" className="sr-only">You found a little set!</span>}
        </LogoTag>

        <div className="flex min-w-0 items-center gap-1 sm:gap-2">
          <nav aria-label="Game mode" className="flex items-center rounded-full bg-neutral-200/70 p-1 dark:bg-neutral-800">
            {/* The Puzzle is the home page, so it comes first, here and wherever the two are listed. */}
            {segment('puzzle', 'Puzzle')}
            {segment('daily', 'Daily Deal', secondary ? 'Daily' : undefined)}
            {mode === 'solo' && segment('solo', 'Practice')}
            {mode === 'multiplayer' && segment('multiplayer', 'Multiplayer', 'Multi')}
          </nav>
          <MenuButton
            sections={[
              {
                items: [
                  ...(streak > 0 ? [{ label: 'Streak', detail: `🔥 ${streak} ${streak === 1 ? 'day' : 'days'}`, onSelect: () => onSwitchMode('daily') }] : []),
                  ...(mode === 'solo' ? [] : [{ label: 'Practice', onSelect: () => onSwitchMode('solo') }]),
                  ...(mode === 'multiplayer' ? [] : [{ label: 'Multiplayer', onSelect: () => onSwitchMode('multiplayer'), badge: othersOnline, live: true }])
                ]
              },
              {
                items: [
                  ...(page === 'archive' ? [] : [{ label: 'Archive', onSelect: () => window.location.assign('/archive') }]),
                  ...(page === 'stats' ? [] : [{ label: 'Stats', onSelect: () => window.location.assign('/stats') }]),
                  { label: 'How to play', onSelect: openHowToPlay },
                  { label: 'Feedback', onSelect: () => openFeedbackDialog({ source: 'menu', mode: mode ?? page ?? null }) }
                ]
              },
              {
                items: [
                  { label: 'Your name', detail: name ?? undefined, onSelect: openNameDialog },
                  ...(email ? [{ label: 'Results email', detail: reminder?.enabled ? 'On' : 'Off', onSelect: openReminderDialog }] : []),
                  { label: 'Sound', onSelect: sound.toggle, checked: sound.enabled },
                  { label: 'Two-card sets', info: 'Pick two cards and the game picks the third', onSelect: twoCard.toggle, checked: twoCard.enabled }
                ]
              },
              email
                ? {
                    items: [
                      { label: 'Sign out', sublabel: email, onSelect: () => void signOut() },
                      { label: 'Sign out everywhere', onSelect: () => void signOut(true) }
                    ]
                  }
                : { items: signInEnabled() ? [{ label: 'Sign in', onSelect: () => openSignInDialog({ source: 'menu' }) }] : [] }
            ]}
          />
        </div>
      </div>
    </header>
  )
}

export default Header
