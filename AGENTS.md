# AGENTS.md — Rewind for iOS

Guidance for AI agents and contributors working on the native iOS companion app for [Rewind](https://github.com/aaronarich/rewind) (`rewind.aarich.dev`).

## Project Overview

- **Targets:** Native SwiftUI iOS app (`Rewind`), Swift Testing unit test target (`RewindTests`), and XCTest UI test target (`RewindUITests`, own scheme) in `Rewind.xcodeproj`.
- **Toolchain & Deployment:** Swift 6.0, iOS 26.0+ deployment target, zero external Swift Package dependencies (links system `libsqlite3.tbd`).
- **Xcode Project Format:** `objectVersion = 77` with `PBXFileSystemSynchronizedRootGroup` for `Rewind/`, `RewindTests/`, and `RewindUITests/`. Adding or deleting `.swift` files inside those folders automatically syncs them into the build targets—no manual `project.pbxproj` edits needed unless changing build settings or `Info.plist` exclusions.
- **Bundle ID & Signing:** `dev.aarich.rewind.ios` (tests: `dev.aarich.rewind.ios.tests`), Automatic signing with team `6ABA68FFVU`.

## Directory Layout

- `Rewind/App/` — `@main` entry (`RewindApp.swift`, `BGAppRefreshTask` + `BGProcessingTask`), DI container (`AppContainer.swift`), warm opaque tab shell with docked Now Playing capsule (`RootTabView.swift`).
- `Rewind/Theme/` — Family.co-inspired design tokens & formatters (`RewindTheme.swift`), per-band functional accents (`BandPaint.swift`), 4×4 Bayer color dither renderer (`BayerDitherRenderer.swift`), brand/card components (`BrandComponents.swift`), tactile controls & sliding segmented controls (`Controls.swift`), dynamic floating trays (`FamilyTray.swift`), dither loading indicators & archive sync banner (`LoadingIndicators.swift`).
- `Rewind/Models/` — Domain models (`DomainModels.swift`) and Rewind/Inertia/ListenBrainz DTOs + zero-allocation RFC3339 date parser (`APIModels.swift`).
- `Rewind/Whimsy/` — Playful pixel & cassette effects: shared pixel surface (`PixelSurface.swift`), full-screen particles (`PixelField.swift`), app-wide state and overlay (`Whimsy.swift`), large cover effects (`CoverEffects.swift`), cassette playhead (`Playhead.swift`), spilled-tape cassette pull-to-refresh (`CassetteRefresh.swift`), landing rows (`Landings.swift`), hold to rewind (`HoldToRewind.swift`).
- `Rewind/Storage/` — `libsqlite3` wrapper (`SQLiteConnection.swift`), actor-isolated SQLite mirror + FTS5 + covering-index stats + keyset history + report cache (`RewindDatabase.swift`), Keychain (`KeychainStore.swift`), two-tier memory/disk LRU artwork + dither cache (`ArtworkCache.swift`).
- `Rewind/Networking/` — Tuned HTTP client with bounded ETag LRU & 429 Retry-After parsing (`RewindAPIClient.swift`) and two-phase head + automatic full incremental archive sync (`SyncEngine.swift`).
- `Rewind/Tracking/` — On-device Apple Music scrobbler (`AppleMusicScrobbler.swift`), foreground-only Spotify live Now Playing (`SpotifyRemoteTracker.swift`), unified Now Playing coordinator (`NowPlayingCoordinator.swift`).
- `Rewind/Features/` — Views grouped by feature (`Overview`, `Library`, `History`, `Search`, `NowPlaying`, `Onboarding`, `Settings`).
- `Rewind/Resources/` — `Info.plist`, `Assets.xcassets`, bundled OFL fonts (`SpaceGrotesk-Variable.ttf`, `SpaceMono-Regular.ttf`, `SpaceMono-Bold.ttf`).
- `RewindTests/` — Swift Testing suites (`RewindDatabaseTests`, `AppleMusicDiffTests`, `SyncEngineTests`, `ThemeFormattingTests`, `PaginationTests`, `WhimsyTests`).
- `RewindUITests/` — XCTest UI smoke tests driving the Demo Library (sliding controls, floating filter/sort/date trays, pagination, cassette pull-to-refresh, search, settings, and hit-region accessibility audit).
- `backend-patch/` — Optional 2-endpoint Rust patch for `aaronarich/rewind` adding cursor sync (`GET /api/sync/listens`) and authenticated delete (`DELETE /api/sync/listens/{listen}`).

## Design System (Family.co-Inspired + Rewind Whimsy)

- **No Liquid Glass:** Do **not** use `.glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass)`, or `.buttonStyle(.glassProminent)`. All chrome, controls, pills, trays, and bars use warm opaque tactile surfaces with subtle borders and spring press physics (`TactilePressStyle`).
- **Palette (`RewindColor` & `BandPaint`):**
  - Warm linen light canvas (`#F7F6F3`), crisp white floating cards (`#FFFFFF`), warm stone recessed tracks (`#EEEDE8`), and Wallet Black ink/CTAs (`#171717`).
  - Deep obsidian dark canvas (`#0E0E10`), charcoal cards (`#18181B`), dark stone tracks (`#242428`), and linen white ink/CTAs (`#F5F4F1`).
  - Four functional accents via `.band(_:)`, all verified >= 4.5:1 WCAG AA on both canvas and card in both themes (`BandPaintTests`):
    - `.lead` — Ether Blue (`#0066D6` / `#52ADFF`, pop `#0086FC`)
    - `.red` — Signal Coral-Orange (`#CC3100` / `#FF7048`, pop `#FF450A`) for Artists
    - `.green` — Mint Emerald (`#007A47` / `#2EE090`, pop `#00C472`) for Tracks & synced state
    - `.last` — Honey Gold (`#995F00` / `#FFC63D`, pop `#F0A500`) for Albums
- **Typography (`RewindFont`):** Space Grotesk (`displayTitle`, `metricValue`, `metricCompact`, `sectionTitle`, `body`, `bodyMedium`, `buttonLabel`, `pillLabel`, `caption`, `eyebrow`) for UI copy and controls; Space Mono (`monoMetric`, `monoLabel`, `monoSmall`, `monoMicro`) with `.monospacedDigit()` for metrics, ranks, durations, and timestamps. Every token scales with Dynamic Type (`relativeTo:`).
- **Shared Controls & Trays (`Theme/Controls.swift`, `Theme/FamilyTray.swift`):**
  - `FamilyCard` — elevated continuous-corner (`22pt`) card container.
  - `FamilySegmentedControl` / `RangeSwitcherBar` — sliding thumb segmented switcher with `matchedGeometryEffect` spring motion.
  - `FamilyButton` — capsule CTA (`primary`, `brand`, `secondary`, `destructive`, `minHeight: 50`).
  - `FilterPillButton` — tactile capsule filter chip that opens a `FamilyTray` (replaces nested system dropdown `Menu`s).
  - `FamilyTray` + `TrayOptionRow` — dynamic self-sizing floating bottom tray (`32pt` corners) used for Library range/sort, History unified date picker, Page Jumper, and API Token entry.
  - `TagButton` — playful soft-tinted capsule action chip (`Reset`, `All years`, `Load older`), native >=44pt hit target.
  - `SectionPager` (`PagedSection.swift`) — circular 44pt Prev/Next buttons + animated expanding capsule dots + tap-to-jump `PageJumperTray`.
- **4×4 Bayer Color Dither (`BayerDitherRenderer`):** Exact CoreGraphics port of `DitheredImage.tsx`. Do **not** switch back to `.metal` shaders—requiring Xcode's optional Metal Toolchain breaks CLI builds on machines without it installed.
- **Spilled-Tape Cassette Pull-to-Refresh (`Whimsy/CassetteRefresh.swift`):** Use `CassetteRefreshScrollView` instead of `.refreshable`. Pulling down reveals the 404-inspired cassette and unspools its magnetic tape 1:1 with drag; releasing winds the trembling ribbon back into the thickening left reel while loading, flips `REW` → `SIDE A`, and plays the joyful tape hop (all calmed under Reduce Motion).
- **44pt Touch Targets:** Every interactive control reaches >=44×44pt natively. Keep `RewindUITests.testHitRegionsOnMainScreens` passing.

## Data, Sync, & Performance Invariants

- **Automatic Full Incremental Sync (`SyncEngine.swift`):**
  - **Phase 1 (Fast Head Sync):** Flushes pending Apple Music scrobbles and catches up all new plays since `latestPlayedAt()` (never blocked by historical archive size).
  - **Phase 2 (Automatic Full Incremental Backfill):** Automatically mirrors 100% of the web database locally with **zero 4,000-track ceiling**, persisting cursors (`backfill_next_page`, `backfill_anchor_total`, `last_remote_id`) after every batch. Works on BOTH unpatched public `/api/users/{username}/recent` (with drift compensation + polite 1.5s pacing + `429 Retry-After` cooldown) AND `/api/sync/listens` cursor sync. Continues automatically in foreground sessions and iOS `BGAppRefreshTask` (`dev.aarich.rewind.sync`) / `BGProcessingTask` (`dev.aarich.rewind.backfill`).
  - `libraryRevision` vs `archiveRevision`: deep historical backfill bumps `archiveRevision` coarsely (every ~1,000 rows and on completion) so History/Search refresh without hammering Overview's `/stats` network fetch.
- **Fast Date Parsing & SQLite Indexing:** `RewindDateParser` uses zero-allocation UTF-8 RFC3339 parsing + Hinnant civil math (never reintroduce per-listen `ISO8601DateFormatter` allocation). `RewindDatabase` uses covering-index-first CTEs for all-time stats/browse, unary `+` for ranged queries, `WHERE` no-op guards on `upsertListens` to prevent unnecessary FTS5 trigger re-indexing, and keyset pagination for History scrolling.
- **Unified Stats & On-Demand Reports:** Overview and partially-synced Library fetch authoritative `/api/users/{username}/stats` (bounded LRU weak ETag cache) and drill-downs fetch Inertia JSON (`/user/{username}/artist|album|track`) with 409 version handshake, persisted in SQLite `cached_reports`. Never clobber cached server reports on failed refreshes.
- **Artwork Performance:** `ArtworkCache` downsamples via ImageIO off-main with bounded LRU disk pruning (~150 MB), and `DitheredArtworkView` uses a single-layer fast path when `allowPressReveal == false` and dithering is on.

## Build & Test Commands

Run unit tests on iOS Simulator:
```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme Rewind \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro" \
  CODE_SIGNING_ALLOWED=NO
```

Run UI tests (drives Demo Library, runs hit-region audit, and saves screen screenshots):
```bash
xcodebuild test \
  -project Rewind.xcodeproj \
  -scheme RewindUITests \
  -destination "platform=iOS Simulator,name=iPhone 15 Pro"
```
