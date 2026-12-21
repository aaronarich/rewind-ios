# AGENTS.md — Rewind for iOS

Guidance for AI agents and contributors working on the native iOS companion app for [Rewind](https://github.com/aaronarich/rewind) (`rewind.aarich.dev`).

## Project Overview

- **Target:** Native SwiftUI iOS app (`Rewind`) + Swift Testing unit test target (`RewindTests`) in `Rewind.xcodeproj`.
- **Toolchain & Deployment:** Swift 6.0, iOS 26.0+ deployment target (uses iOS 26/27 Liquid Glass APIs), zero external Swift Package dependencies (links system `libsqlite3.tbd`).
- **Xcode Project Format:** `objectVersion = 77` with `PBXFileSystemSynchronizedRootGroup` for both `Rewind/` and `RewindTests/`. Adding or deleting `.swift` files inside those folders automatically syncs them into the build targets—no manual `project.pbxproj` edits needed unless changing build settings or `Info.plist` exclusions.
- **Bundle ID & Signing:** `dev.aarich.rewind.ios` (tests: `dev.aarich.rewind.ios.tests`), Automatic signing with team `6ABA68FFVU`.

## Directory Layout

- `Rewind/App/` — `@main` entry (`RewindApp.swift`, `BGAppRefreshTask`), DI container (`AppContainer.swift`), Liquid Glass tab shell (`RootTabView.swift`).
- `Rewind/Theme/` — Design tokens & formatters (`RewindTheme.swift`), 4×4 Bayer color dither renderer (`BayerDitherRenderer.swift`), reusable editorial + Liquid Glass components (`BrandComponents.swift`).
- `Rewind/Models/` — Domain models (`DomainModels.swift`) and Rewind/Inertia/ListenBrainz DTOs (`APIModels.swift`).
- `Rewind/Storage/` — `libsqlite3` wrapper (`SQLiteConnection.swift`), actor-isolated SQLite mirror + FTS5 + report cache (`RewindDatabase.swift`), Keychain (`KeychainStore.swift`), two-tier memory/disk artwork + dither cache (`ArtworkCache.swift`).
- `Rewind/Networking/` — HTTP client (`RewindAPIClient.swift`) and sync/caching coordinator (`SyncEngine.swift`).
- `Rewind/Tracking/` — On-device Apple Music scrobbler (`AppleMusicScrobbler.swift`), foreground-only Spotify live Now Playing (`SpotifyRemoteTracker.swift`), unified Now Playing coordinator (`NowPlayingCoordinator.swift`).
- `Rewind/Features/` — Views grouped by feature (`Overview`, `Library`, `History`, `Search`, `NowPlaying`, `Onboarding`, `Settings`).
- `Rewind/Resources/` — `Info.plist`, `Assets.xcassets`, bundled OFL fonts (`SpaceGrotesk-Variable.ttf`, `SpaceMono-Regular.ttf`, `SpaceMono-Bold.ttf`).
- `RewindTests/` — Swift Testing suites (`RewindDatabaseTests`, `AppleMusicDiffTests`, `SyncEngineTests`, `ThemeFormattingTests`).
- `backend-patch/` — Optional 2-endpoint Rust patch for `aaronarich/rewind` adding cursor sync (`GET /api/sync/listens`) and authenticated delete (`DELETE /api/sync/listens/{listen}`).

## Design System & Liquid Glass Rules

Match `aaronarich/rewind`'s web aesthetic (`resources/css/app.css`) faithfully:

- **Palette (`RewindColor`):**
  - Brand cobalt `#2732FF` for fills carrying white text (BrandMark, active pills, bar charts, Now Playing banner).
  - Accent `#2732FF` (light) / `#7A84FF` (dark) for text, borders, and outlines on paper.
  - Paper `#FFFFFF` / `#0A0A0B`, Surface `#FAFAFA` / `#111113`, Ink `#000000` / `#F2F2F3`, 1px editorial Rule `#000000` / `#E4E4E7`.
- **Typography (`RewindFont`):** Space Grotesk (`Font.custom("Space Grotesk", ...).weight(...)`) for UI copy and headings; Space Mono (`SpaceMono-Regular` / `SpaceMono-Bold`) with `.monospacedDigit()` for metrics, ranks, timestamps, and uppercase micro-labels.
- **4×4 Bayer Color Dither (`BayerDitherRenderer`):** Exact CoreGraphics port of `DitheredImage.tsx` (4×4 Bayer matrix, 4 shades/channel, centered square crop, `.interpolation(.none)` overlay cached in `ArtworkCache`). Do **not** switch back to `.metal` shaders—requiring Xcode's optional Metal Toolchain breaks CLI builds on machines without it installed.
- **Liquid Glass Button Gotcha (Critical):**
  - Never apply `.glassEffect(.regular.interactive(), in: .capsule)` *outside* a `.buttonStyle(.plain)` `Button`—on iOS 26/27 it intercepts touch events and silently prevents the button action from firing.
  - Prefer native `.buttonStyle(.glassProminent)` (with `.tint(RewindColor.brand)`) and `.buttonStyle(.glass)`.
  - For custom segmented pills or `Menu` labels inside `GlassEffectContainer`, apply `.contentShape(.capsule)` and `.glassEffect(...)` *without* `.interactive()` inside the `label:`.
- **iOS 26.0 vs 26.1 APIs:** Keep `.tabViewBottomAccessory(isEnabled:content:)` behind `if #available(iOS 26.1, *)` with the iOS 26.0 `tabViewBottomAccessory(content:)` fallback (see `NowPlayingBottomAccessoryModifier` in `RootTabView.swift`).

## Data, Sync, & On-Demand Caching Invariants

- **Unified Stats Are Authoritative:** Overview (`7D / 30D / 90D / 365D / ALL`) and Library top-50 views fetch directly from `GET /api/users/{username}/stats` (using weak ETag `If-None-Match` / `304`) and cache each response in SQLite `cached_reports`. Do **not** compute All-Time stats solely from partial local listens when connected to a server.
- **On-Demand Drill-Down Caching:** Artist, Album, and Track views render cached `cached_reports` immediately (0ms) and fetch full server reports via Inertia JSON (`GET /user/{username}/{artist|album|track}` with `X-Inertia: true`). `RewindAPIClient.getInertia` handles `409 Conflict` automatically by caching the returned `X-Inertia-Version` header and retrying once.
- **Never Clobber Cached Server Data on Failed Refresh:** Local SQLite report computation (`database.artistReport`, etc.) is only a fallback when `report == nil` (or in Demo Mode). Failed or cancelled refreshes must keep the existing authoritative report intact.
- **Protect `.refreshable` Requests from Cancellation:** SwiftUI cancels `.refreshable` tasks when scroll views bounce on release. Keep on-demand refresh methods in `SyncEngine` wrapped in independent `Task { ... }.value` blocks so in-flight HTTP requests complete cleanly.
- **Lightweight Initial Sync:** Default startup/foreground sync pulls only the latest 100 plays (page 1 of `/api/users/{username}/recent`), or cursor deltas if `/api/sync/listens` is deployed. Older history pages load and cache on demand as the user scrolls `HistoryView`.

- **Report Freshness & Coalescing:** Every on-demand report goes through `SyncEngine.remoteReport`, which serves the SQLite copy if it was fetched <60s ago, shares one HTTP call between concurrent identical requests, and only hits the network unconditionally when `force: true` (pull-to-refresh). A sync that adds listens clears freshness; a sync that changes nothing does not bump `libraryRevision`.
- **History Never Collapses on Sync:** `HistoryView` resets to page one only when the query/period changes. `libraryRevision` changes reload in place (`reload(reset: false)`) so background syncs and server paging keep the scroll position.

## Drill-Down Pagination & Artwork

- **10 Per Page:** Artist / Album / Track sections (top tracks, top albums, recent plays) render through `PagedSection` (`Features/Library/PagedSection.swift`), which pages the already-downloaded report client-side with a `SectionPager` (Prev / `11–20 OF 87` / Next, 44pt targets, VoiceOver announcements). Pass `rankOffset` / `peakPlays` so ranks and proportion bars stay global across pages, and scroll the section header back into view in `onPageChange`.
- **Artwork Is Downsampled Off-Main:** `ArtworkCache` decodes with ImageIO on detached tasks at the display size (`maxPixelSize` 300 for thumbnails, 640 for tiles) and exposes a synchronous `cachedPair` peek so `DitheredArtworkView` renders warm images on the first frame. Do not reintroduce `UIImage(data:)` decoding or disk reads on the actor.

## Playback Tracking Boundaries

- **Spotify:** iOS does not allow reading other apps' `MPNowPlayingInfoCenter`, and `SPTAppRemote` disconnects ~30s after backgrounding. Keep Spotify scrobbling on Rewind's server-side poller. `SpotifyRemoteTracker` is **foreground-only** (native `SpotifyiOS` SDK via `#if canImport(SpotifyiOS)`, or built-in PKCE Web API fallback) and must disconnect when leaving `.active`.
- **Apple Music:** `AppleMusicScrobbler` combines `MPMediaLibrary` `playCount`/`lastPlayedDate` snapshot diffing (baseline snapshot on first run so history is never re-scrobbled) with `MusicKit` `MusicRecentlyPlayedRequest<Track>` (for non-library catalog streams). Always enqueue detected plays into SQLite `pending_scrobbles` first and flush to Rewind's existing ListenBrainz endpoint `POST /1/submit-listens` (`Authorization: Token <token>`).

## Build, Test, & Deploy Commands

Run tests on iOS Simulator:
```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme Rewind \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro" \
  CODE_SIGNING_ALLOWED=NO
```

Build, install, and launch on a paired physical iPhone:
```bash
xcrun devicectl list devices
xcodebuild build \
  -project Rewind.xcodeproj \
  -scheme Rewind \
  -destination "id=<DEVICE_UDID>" \
  -derivedDataPath /tmp/rewind-phone-dd \
  -allowProvisioningUpdates
xcrun devicectl device install app --device <DEVICE_UDID> \
  /tmp/rewind-phone-dd/Build/Products/Debug-iphoneos/Rewind.app
xcrun devicectl device process launch --device <DEVICE_UDID> \
  --terminate-existing dev.aarich.rewind.ios
```

Archive for TestFlight / App Store Connect:
```bash
xcodebuild archive \
  -project Rewind.xcodeproj \
  -scheme Rewind \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath /tmp/Rewind.xcarchive \
  -allowProvisioningUpdates
```
