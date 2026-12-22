# Rewind for iOS

A native SwiftUI companion app for [Rewind](https://github.com/aaronarich/rewind), a self-hosted music listening history and scrobbler. It automatically mirrors your entire Rewind database onto the phone, browses it offline, and scrobbles Apple Music plays back to your server.

The app pairs Rewind's signature 4×4 Bayer color-dithered artwork and playful cassette whimsy with a warm, tactile, Family.co-inspired interface: alabaster/obsidian canvases, crisp floating cards, Ether Blue / Signal Coral / Mint Emerald / Honey Gold section accents, sliding segmented controls, and dynamic bottom trays.

## Features

**Browse**

- **Overview** — scrobbles, artists, tracks, and listening time for `7D / 30D / 90D / 365D / All`, with color-coded cards for top artists, tracks, albums, and recent plays.
- **Library** — artists, albums, and tracks with tactile filter & sort trays (`Most played`, `Recent`, `A–Z`) across every time range.
- **History** — your full listening archive with keyset scrolling, instant FTS5 filtering, and a unified Year / Month / Day date picker tray with Earlier/Later stepping.
- **Artist, album, and track pages** — totals, an interactive plays-by-year bar chart (tap a year on an artist page to filter it), top tracks, albums, and every play.
- **Search** — instant offline search across artists, albums, tracks, and scrobbles using SQLite FTS5.

**Automatic full incremental sync & tracking**

- **Full database mirroring (no 4,000-track ceiling)** — foreground sync catches up all new plays immediately, while an automatic rate-limit-aware background backfill incrementally mirrors 100% of your web history into SQLite. Works against a stock Rewind server (`/api/users/{username}/recent` with page-drift compensation and `429 Retry-After` pacing) and automatically accelerates when the optional [backend patch](backend-patch/README.md) (`/api/sync/listens`) is installed. Continues automatically via iOS `BGAppRefreshTask` and `BGProcessingTask`.
- **Apple Music on-device scrobbling** — combines `MPMediaLibrary` play-count diffing with MusicKit recently-played catalog streams, queuing offline and flushing to `POST /1/submit-listens`.
- **Foreground Spotify Live Now Playing** — uses native `SpotifyiOS` App Remote (if linked) or PKCE Web API while open, leaving background scrobbling to your Rewind server's poller.

**Interface & Whimsy**

- **Spilled-tape cassette pull-to-refresh** — pulling down reveals a pixel-art cassette inspired by Rewind's web 404 page and unspools its magnetic tape 1:1 with your drag; releasing winds the trembling ribbon back into the thickening left reel while syncing, flips the label to `SIDE A`, and plays a joyful hop when complete.
- **Playful, accessible controls** — warm tactile cards, spring-press buttons, fluid sliding segmented controls, dynamic floating bottom trays (replacing nested dropdowns), and interactive dot/pill pagination with a tap-to-jump page tray.
- **Every control meets accessibility standards** — >=44×44pt hit targets, >=4.5:1 WCAG AA contrast across light and dark themes, Dynamic Type scaling, VoiceOver labels, and full Reduce Motion support.
- **More Rewind whimsy** — walking cassette playhead that hops on tap, crumbling Bayer covers on track change, finger flashlight to peek through the dither, pixel dust puffs for newly landed scrobbles, round-number scrobble confetti, hold-the-logo-to-rewind-to-top with VHS tracking static, 5-tap Game Boy color mode, and radial Bayer pixel flood on theme switches.

## Requirements

- Xcode 26 or later
- iOS 26.0 or later
- No external Swift Package dependencies (links system `libsqlite3`)

## Getting started

1. Open `Rewind.xcodeproj` in Xcode.
2. Select the `Rewind` scheme and run it on a simulator or device.
3. Enter your Rewind server URL, username, and optional API token (Rewind → Settings → API Tokens), or tap **Explore Demo Library** to try the app with sample data.

## Tests

Unit tests (Swift Testing) cover the SQLite mirror, fast RFC3339 date parser, full incremental backfill (past 4,000 tracks, page drift, 429 pacing), Apple Music diffing, cassette tape model, WCAG contrast, and pagination:

```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme Rewind \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro" \
  CODE_SIGNING_ALLOWED=NO
```

UI tests drive the Demo Library end to end—testing sliding controls, floating filter/sort/date trays, cassette pull-to-refresh, pagination, search, settings, and running the system hit-region accessibility audit:

```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme RewindUITests \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro"
```
