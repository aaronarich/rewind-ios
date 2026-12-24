# Rewind for iOS

A native SwiftUI companion app for [Rewind](https://github.com/aaronarich/rewind), a self-hosted music listening history and scrobbler. It mirrors your Rewind library onto the phone, browses it offline, and scrobbles Apple Music plays back to your server.

The app follows the Rewind web design: Space Grotesk and Space Mono type, a cobalt-on-paper palette, 1px editorial rules, and the 4×4 Bayer colour dither on artwork. Navigation chrome uses iOS 26 Liquid Glass.

## Features

**Browse**

- **Overview** — scrobbles, artists, tracks, and listening time for `7D / 30D / 90D / 365D / ALL`, with top artists, tracks, albums, and recent plays.
- **Library** — artists, albums, and tracks, filterable by range and sortable by plays, name, or recency.
- **History** — every scrobble, filterable by year, month, and day with earlier/later stepping, plus text filtering.
- **Artist, album, and track pages** — totals, a plays-by-year chart (tap a year on an artist page to filter it), top tracks, albums, and every play.
- **Search** — instant offline search across artists, albums, tracks, and scrobbles using SQLite FTS5.

**Sync and tracking**

- Mirrors listening history into an on-device SQLite database. Works against a stock Rewind server and switches to faster cursor sync when the optional [backend patch](backend-patch/README.md) is installed.
- Scrobbles Apple Music plays on-device (media library play-count diffing plus MusicKit recently-played) and submits them to Rewind's ListenBrainz-compatible endpoint. Plays are queued offline and flushed in the background.
- Moves your library between Spotify and Apple Music (Settings, Library Transfer), working with the Rewind server: songs, albums, artists and playlists in either direction. Nothing is added until you tap, and it can stop and resume. Keep the screen open while it works.
- Shows live Spotify Now Playing while the app is in the foreground. Spotify scrobbling itself stays on Rewind's server-side poller, because iOS suspends background apps.

**Interface**

- Long lists are paged ten at a time. Reports are downloaded and cached whole, then paged on the device, so moving between pages is instant and works offline.
- Every control has at least a 44pt touch target, supports Dynamic Type, and is labelled for VoiceOver. Motion respects Reduce Motion.
- Loading states use a dither motif that matches the artwork: a 4×4 block that fills in Bayer order, and a dithered sweep bar for background refreshes.
- Album tiles zoom into their album page; paged sections slide in the direction you are paging.

## Requirements

- Xcode 26 or later
- iOS 26.0 or later
- No package dependencies (the app links the system `libsqlite3`)

## Getting started

1. Open `Rewind.xcodeproj` in Xcode.
2. Select the `Rewind` scheme and run it on a simulator or device.
3. On first launch, enter your Rewind server URL, username, and an optional API token (Rewind → Settings → API Tokens). Or tap **Explore Demo Library** to try the app with sample data and no server.

An API token is only needed for scrobbling Apple Music plays, deleting scrobbles and moving your library. Browsing uses Rewind's public endpoints.

Library transfer also needs the **MusicKit** app service enabled for the App ID (Apple Developer portal, Identifiers, your App ID, App Services), an Apple Music subscription with Sync Library on, and a real device (the simulator has no Apple Music account).

## Tests

Unit tests (Swift Testing) cover the SQLite mirror, sync engine, Apple Music diffing, formatting, pagination, and library transfer (against a fake Apple Music):

```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme Rewind \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro" \
  CODE_SIGNING_ALLOWED=NO
```

UI tests drive the Demo Library end to end. They check that the glass controls respond to taps, that every paged section pages, that the year filter, menus, search, and album transition work, and they run the system accessibility audit for undersized hit regions:

```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme RewindUITests \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro"
```

## Project layout

| Path | Contents |
| --- | --- |
| `Rewind/App/` | App entry point, dependency container, tab shell |
| `Rewind/Theme/` | Colours, type scale, layout metrics, shared controls, loading indicators, dither renderer |
| `Rewind/Models/` | Domain models and API response types |
| `Rewind/Storage/` | SQLite wrapper and mirror, Keychain, artwork cache |
| `Rewind/Networking/` | HTTP client and sync engine |
| `Rewind/Tracking/` | Apple Music scrobbler, Spotify Now Playing |
| `Rewind/Features/` | Screens, grouped by feature |
| `RewindTests/` | Unit tests |
| `RewindUITests/` | UI tests |
| `backend-patch/` | Optional server patch for cursor sync and authenticated delete |

[`AGENTS.md`](AGENTS.md) documents the design system rules, data and caching invariants, and device build commands for contributors and coding agents.

## Optional setup

### Native Spotify App Remote

Out of the box the app uses Spotify's Web API with PKCE for foreground Now Playing. To use Spotify's native SDK instead:

1. Download `SpotifyiOS.xcframework` from the [Spotify iOS SDK](https://github.com/spotify/ios-sdk) releases and add it to the `Rewind` target under **Frameworks, Libraries, and Embedded Content**.
2. Register `rewind-ios://spotify-callback` as a redirect URI for your app in the Spotify Developer Dashboard.
3. Enter your Spotify Client ID in the app under **Settings → Spotify**.

### Faster sync on your server

[`backend-patch/README.md`](backend-patch/README.md) describes a two-endpoint patch for Rewind that adds cursor-based sync and authenticated scrobble deletion.

## Licences

Space Grotesk and Space Mono are bundled under the SIL Open Font License.
