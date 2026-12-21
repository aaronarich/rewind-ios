import SwiftUI

/// Settings screen covering Rewind Server sync, Apple Music on-device scrobbling,
/// foreground Spotify App Remote / PKCE configuration, and visual preferences.
struct SettingsView: View {
    @Environment(AppContainer.self) private var container
    @State private var cacheSizeBytes: Int64 = 0
    @State private var tokenInput: String = ""
    @State private var showTokenSheet = false
    @State private var tokenStatusMessage: String?

    var body: some View {
        @Bindable var app = container
        @Bindable var apple = container.appleMusicScrobbler
        @Bindable var spotify = container.spotifyTracker

        List {
            // MARK: - Rewind Instance & Local Mirror
            Section {
                LabeledContent("Instance") {
                    Text(container.isDemoMode ? "Demo Library" : container.serverURLString)
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(RewindColor.inkMuted)
                }
                LabeledContent("Username") {
                    Text("@\(container.username)")
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(RewindColor.accent)
                }
                LabeledContent("API Token") {
                    Text(container.hasAPIToken ? "Stored in Keychain" : "Not set")
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(container.hasAPIToken ? RewindColor.accent : RewindColor.inkMuted)
                }
                LabeledContent("Cached Scrobbles") {
                    Text(container.syncEngine.status.syncedCount.formatted())
                        .font(RewindFont.monoMetric)
                        .monospacedDigit()
                }
                LabeledContent("Cached Pages") {
                    Text("\(container.syncEngine.cachedReportCount) reports")
                        .font(RewindFont.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(RewindColor.inkMuted)
                }
                LabeledContent("Sync Mode") {
                    Text(container.syncEngine.status.usesSyncEndpoint ? "Incremental Cursor (/api/sync)" : "Public API (/recent)")
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(RewindColor.inkMuted)
                }
                if let lastSync = container.syncEngine.status.lastSyncedAt {
                    LabeledContent("Last Synced") {
                        Text(RewindFormat.relativeTime(from: lastSync))
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }
                if let err = container.syncEngine.status.lastError {
                    Text(err)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.danger)
                }

                Button("Sync Now") {
                    Task { await container.syncNow(fullResync: false) }
                }
                .disabled(container.syncEngine.status.isSyncing || container.isDemoMode)

                Button("Full Library Re-Sync") {
                    Task { await container.syncNow(fullResync: true) }
                }
                .disabled(container.syncEngine.status.isSyncing || container.isDemoMode)

                Button("Update API Token") {
                    showTokenSheet = true
                }
            } header: {
                Text("REWIND SERVER & SQLITE MIRROR")
                    .font(RewindFont.monoSmall)
            }

            // MARK: - Apple Music On-Device Scrobbler
            Section {
                Toggle("Track Apple Music Plays", isOn: $apple.isEnabled)
                    .tint(RewindColor.brand)

                LabeledContent("Permission") {
                    Text(apple.authState.rawValue)
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(apple.authState == .authorized ? RewindColor.accent : RewindColor.inkMuted)
                }

                if apple.authState != .authorized {
                    Button("Grant Apple Music Access") {
                        Task { _ = await apple.requestAuthorization() }
                    }
                }

                LabeledContent("Pending Queue") {
                    Text("\(container.syncEngine.pendingCount) queued")
                        .font(RewindFont.monoSmall)
                        .monospacedDigit()
                }

                if let lastScan = apple.lastScanAt {
                    LabeledContent("Last Scan") {
                        Text(RewindFormat.relativeTime(from: lastScan))
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }

                Button("Scan Apple Music & Flush Queue") {
                    Task {
                        _ = await apple.scanForNewPlays()
                        _ = await container.syncEngine.flushPendingScrobbles(hasAPIToken: container.hasAPIToken)
                    }
                }
                .disabled(!apple.isEnabled || !container.hasAPIToken)
            } header: {
                Text("APPLE MUSIC ON-DEVICE SCROBBLER")
                    .font(RewindFont.monoSmall)
            } footer: {
                Text("Diffs MPMediaLibrary play counts (library tracks) and MusicKit recently played (catalog streams), queuing plays locally and posting to POST /1/submit-listens.")
                    .font(RewindFont.caption)
            }

            // MARK: - Spotify Foreground Live Now Playing
            Section {
                Toggle("Foreground Live Now Playing", isOn: $spotify.isEnabled)
                    .tint(RewindColor.brand)

                LabeledContent("Transport") {
                    Text(spotify.hasNativeSDKLinked ? "SpotifyiOS App Remote SDK" : "Foreground Web API (PKCE)")
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(RewindColor.inkMuted)
                }

                LabeledContent("Status") {
                    Text(spotify.statusMessage)
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(spotify.isConnected ? RewindColor.accent : RewindColor.inkMuted)
                }

                TextField("Spotify Client ID", text: $spotify.clientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(RewindFont.monoSmall)

                Button(spotify.hasAccessToken ? "Reconnect Spotify" : "Authorize Spotify") {
                    spotify.authorizeAndConnect()
                }
                .disabled(spotify.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if spotify.hasAccessToken {
                    Button("Disconnect Spotify", role: .destructive) {
                        spotify.disconnect(clearCredentials: true)
                    }
                }

                if let err = spotify.lastError {
                    Text(err)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.danger)
                }
            } header: {
                Text("SPOTIFY FOREGROUND LIVE NOW PLAYING")
                    .font(RewindFont.monoSmall)
            } footer: {
                Text("Active only while Rewind is open. Background Spotify scrobbling stays on your Rewind server's poller so iOS never drops plays. Redirect URI: rewind-ios://spotify-callback.")
                    .font(RewindFont.caption)
            }

            // MARK: - Appearance & Cache
            Section {
                Picker("Theme", selection: $app.appearance) {
                    ForEach(RewindAppearance.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                Toggle("4×4 Bayer Color Dither", isOn: $app.bayerDitherEnabled)
                    .tint(RewindColor.brand)

                LabeledContent("Artwork Disk Cache") {
                    Text(ByteCountFormatter.string(fromByteCount: cacheSizeBytes, countStyle: .file))
                        .font(RewindFont.monoSmall)
                }

                Button("Clear Artwork Cache") {
                    Task {
                        await container.artworkCache.clearCache()
                        cacheSizeBytes = await container.artworkCache.diskSizeBytes()
                    }
                }
            } header: {
                Text("AESTHETICS & CACHE")
                    .font(RewindFont.monoSmall)
            }

            // MARK: - Account
            Section {
                Button("Switch Server / Sign Out", role: .destructive) {
                    Task { await container.signOut() }
                }
            }
        }
        .navigationTitle("Settings")
        .task {
            cacheSizeBytes = await container.artworkCache.diskSizeBytes()
            await container.syncEngine.refreshLocalCounters()
        }
        .sheet(isPresented: $showTokenSheet) {
            NavigationStack {
                Form {
                    Section("ListenBrainz / Rewind API Token") {
                        SecureField("Paste token", text: $tokenInput)
                            .font(RewindFont.monoMetric)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if let tokenStatusMessage {
                            Text(tokenStatusMessage)
                                .font(RewindFont.caption)
                                .foregroundStyle(RewindColor.danger)
                        }
                    }
                }
                .navigationTitle("API Token")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showTokenSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task {
                                do {
                                    try await container.connectAccount(
                                        serverURL: container.serverURLString,
                                        username: container.username,
                                        apiToken: tokenInput
                                    )
                                    tokenInput = ""
                                    tokenStatusMessage = nil
                                    showTokenSheet = false
                                } catch {
                                    tokenStatusMessage = error.localizedDescription
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
