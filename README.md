# Rewind for iOS

Native SwiftUI companion app for [Rewind](https://github.com/aaronarich/rewind) (`rewind.aarich.dev`), designed with iOS 26/27 **Liquid Glass** navigation chrome, Rewind's exact **Space Grotesk** / **Space Mono** typography, cobalt & editorial paper palette, and Rewind's signature **4×4 Bayer color dither** artwork renderer.

## Key Features

- **Offline-First Local SQLite Mirror + FTS5 Search:**
  - Mirrors your Rewind listening history into an on-device SQLite WAL database with `COLLATE NOCASE` covering indexes matching `aaronarich/rewind` and an FTS5 full-text index.
  - Sub-millisecond browsing across Overview (`7D / 30D / 90D / 365D / ALL`), Library (Artists / Albums / Tracks), History (Year / Month / Day + `← Earlier` / `Later →` stepping), Artist / Album / Track drill-downs with interactive Plays-by-Year charts, and dedicated Liquid Glass Search.
  - Works out of the box against unpatched Rewind instances via `GET /api/users/{username}/recent`, and automatically upgrades to 1,000-row cursor mirroring (`GET /api/sync/listens`) when the optional patch in `backend-patch/` is applied.
- **Exact Rewind Website Aesthetic + Liquid Glass:**
  - Bundled OFL **Space Grotesk** (variable weight) & **Space Mono** fonts.
  - Exact light (`#ffffff` / `#000000` / `#2732ff`) and dark (`#0a0a0b` / `#f2f2f3` / `#7a84ff` accent) color tokens from `resources/css/app.css`.
  - Native CoreGraphics 4×4 Bayer renderer (`Rewind/Theme/BayerDitherRenderer.swift`) replicating `DitheredImage.tsx`'s exact 4×4 Bayer matrix (4 shades/channel, pixelated `.interpolation(.none)` overlay cached in `ArtworkCache`), smoothly dissolving to crisp full-color artwork on press or lightbox open.
  - Native iOS 26/27 Liquid Glass `TabView` (`.tabBarMinimizeBehavior(.onScrollDown)`, integrated `.search` tab, floating `.tabViewBottomAccessory` Now Playing bar, and `GlassEffectContainer` morphing filter pills).
- **Native On-Device Apple Music Scrobbler:**
  - Combines **`MPMediaLibrary` `playCount` / `lastPlayedDate` snapshot diffing** (with a safe first-run baseline so historical plays are never re-scrobbled) with **MusicKit `MusicRecentlyPlayedRequest<Track>`** (to catch non-library catalog streams).
  - Persists detected plays to an offline SQLite queue (`pending_scrobbles`) and flushes them in batches to Rewind's existing ListenBrainz-compatible **`POST /1/submit-listens`** endpoint (authenticated with your Rewind API token in Keychain).
  - Supports periodic background sync via `BGAppRefreshTask` (`dev.aarich.rewind.sync`).
- **Foreground-Only Spotify Live Now Playing:**
  - Keeps Spotify scrobbling on Rewind's reliable server-side poller (since iOS suspends third-party apps in the background), while providing instant foreground Now Playing via native **`SpotifyiOS` App Remote SDK** (`#if canImport(SpotifyiOS)`) or built-in **Spotify OAuth PKCE** (`rewind-ios://spotify-callback`).

## Building in Xcode

1. Open `Rewind.xcodeproj` in Xcode (requires iOS 26+ SDK / Xcode 26+).
2. Select the `Rewind` scheme and run on an iOS Simulator or physical device.
3. On first launch, either enter your Rewind server URL (`https://rewind.aarich.dev`), username, and optional API token (generated in Rewind → Settings → API Tokens), or tap **Explore Demo Library** to try the app immediately.

### Optional: Linking Native Spotify App Remote SDK

The project compiles with zero external dependencies out of the box (using built-in Spotify PKCE Web API while foregrounded). To enable native IPC via Spotify's iOS SDK:

1. Download `SpotifyiOS.xcframework` from the [Spotify iOS SDK](https://github.com/spotify/ios-sdk) releases and add it to the `Rewind` target's **Frameworks, Libraries, and Embedded Content**.
2. Register `rewind-ios://spotify-callback` as a Redirect URI in your Spotify Developer Dashboard app.
3. Enter your Spotify Client ID in **Rewind iOS → Settings → Spotify Foreground Live Now Playing**.

### Optional: Enabling Fast Incremental Cursor Sync on Your Server

See [`backend-patch/README.md`](backend-patch/README.md) for the minimal two-endpoint patch for `aaronarich/rewind`.
