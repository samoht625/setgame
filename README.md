# Set Daily

**Play free in your browser:** [setdaily.app](https://setdaily.app/)

Set Daily is the card game Set, for phones and desktops. No signup and no download.

| Mode | Path | What it is |
| --- | --- | --- |
| Puzzle | `/` | The home page. Twelve cards hold exactly six sets. Find all six. One a day, same for everyone. `/puzzle` opens it too. |
| Daily Deal | `/daily` | Everyone gets the same deal. Clear the whole deck as fast as you can. One ranked try a day, a new deal at midnight Pacific, streaks, and a result you can share and compare. |
| Practice | `/practice` | Timed games against the clock, as many as you like, with daily, weekly and monthly leaderboards. |
| Multiplayer | `/m` | One shared live table. Whoever finds the most sets wins the round. |
| Stats | `/stats` | The top players of the Puzzle and Daily Deal, by the average share of each day's field they beat, over the last 30 days or all time. Then site-wide numbers: sets found, games per day, how fast each kind of set is found, and the most active named players. |
| Archive | `/archive`, `/puzzle/21`, `/daily/21` | A page for every past Puzzle and Daily Deal, numbered like its share links: the board, the final leaderboard and the solution, and the day to play again as unranked practice. A day joins at 12:15 AM Pacific, 15 minutes after it ends: the same moment its results are final and the results email goes out. |

Players are anonymous by default. Signing in is optional: enter an email, tap the link it sends, and your history follows you to other browsers. An account can also get each day's final results by email, at 12:15 AM Pacific. Each player can switch on two-card sets, where you pick two cards and the game picks the third.

Fan site. Not affiliated with Set Enterprises.

## How it is built

- **Rails 8** serves the pages and a small JSON API, and runs the multiplayer table over Action Cable.
- **React 19 and TypeScript**, bundled by esbuild, with **Tailwind 4** for styles.
- **SQLite** holds accounts, sessions, scores, game replays, player settings and a snapshot of the multiplayer table.
- Email goes through [Resend](https://resend.com). Share images are rendered with Node.

There is no Redis and no background job server. One Puma process owns the multiplayer table in memory, so production runs a single process.

## Run it locally

You need Ruby 3.3 or newer (`.ruby-version` names 3.3.14), Node 22, Yarn 1 and SQLite.

```sh
bin/setup
```

That installs gems and packages, creates the development database, and starts the app at <http://localhost:3000> with JavaScript and CSS watchers. The same steps by hand:

```sh
bundle install
yarn install
bin/rails db:prepare
bin/dev
```

Without `RESEND_API_KEY`, development does not send email. The sign-in link is written to the Rails log instead.

## Test

```sh
bin/rails test     # Rails tests
yarn typecheck     # TypeScript

# Node checks: rules, Daily Deal, card art, rules demo, two-card sets
yarn test:rules && yarn test:daily && yarn test:cards && yarn test:demo && yarn test:two-card
```

Browser tests use Playwright against a server in the test environment. `bin/test-nuc --browser` builds the assets, starts that server and runs every suite above plus the browser specs. See [TESTING.md](TESTING.md).

## Deploy

Production is one Linux host. Puma runs as a user systemd service on a loopback port behind a reverse proxy that terminates TLS, and the SQLite file lives outside the checkout. To deploy, pull on the host and run:

```sh
./scripts/set-prod.sh
```

[DEPLOYMENT.md](DEPLOYMENT.md) covers the environment file, first install, the reminder timer and backups.

## Where things are

| Path | What is there |
| --- | --- |
| `app/services` | Rules, the multiplayer engine, the Puzzle and Daily Deal, replay verification, sign-in, reminders, stats |
| `app/javascript` | The React app |
| `script/` | Development and test tooling, plus the share image renderer |
| `scripts/`, `deploy/` | Production host scripts and systemd units |
| `test/` | Rails tests, and Playwright specs in `test/browser` |
| `app-store/` | App Store listing, screenshots and the script behind the App Store Connect workflow |

[CARD_MAPPING.md](CARD_MAPPING.md) explains how card ids map to number, color, shape and shading. [SECURITY.md](SECURITY.md) lists what must never be committed.
