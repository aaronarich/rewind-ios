import SwiftUI

/// Family.co-inspired Settings screen built from warm tactile cards, inline theme picker with
/// radial pixel flood, live incremental database sync progress, and floating token tray.
struct SettingsView: View {
    @Environment(AppContainer.self) private var container
    @State private var cacheSizeBytes: Int64 = 0
    @State private var tokenInput: String = ""
    @State private var showTokenTray = false
    @State private var showRebuildConfirm = false
    @State private var tokenStatusMessage: String?
    @State private var themeControlFrame: CGRect = .zero

    var body: some View {
        @Bindable var app = container
        @Bindable var apple = container.appleMusicScrobbler
        @Bindable var spotify = container.spotifyTracker

        ScrollView {
            VStack(spacing: RewindMetrics.sectionSpacing) {
                serverSyncCard
                appleMusicCard(apple: $apple)
                spotifyCard(spotify: $spotify)
                appearanceCard(app: $app)
                accountCard
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(RewindColor.paper)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            cacheSizeBytes = await container.artworkCache.diskSizeBytes()
            await container.syncEngine.refreshLocalCounters()
        }
        .sheet(isPresented: $showTokenTray) {
            tokenTray
        }
        .confirmationDialog(
            "Rebuild local database?",
            isPresented: $showRebuildConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear & Re-Sync Everything", role: .destructive) {
                Task { await container.syncNow(fullResync: true, wipeLocalFirst: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears the on-device SQLite mirror and downloads your full listening history again from your Rewind server.")
        }
    }

    // MARK: - Server & Automatic Sync Card

    private var serverSyncCard: some View {
        let syncStatus = container.syncEngine.status
        return FamilyCard(padding: RewindMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: 14) {
                cardHeader(
                    title: "Rewind Sync",
                    subtitle: container.isDemoMode ? "Demo Library" : container.serverURLString,
                    systemImage: "arrow.triangle.2.circlepath",
                    paint: .lead,
                    badge: syncBadgeText(syncStatus),
                    badgePaint: syncStatus.isFullySynced ? .green : .lead
                )

                // Live Archive Sync Progress
                if let total = syncStatus.totalRemoteCount, total > 0 {
                    let fraction = syncStatus.progress ?? 0
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(syncStatus.isFullySynced ? "Full library mirrored" : "Incremental archive mirror")
                                .font(RewindFont.captionMedium)
                                .foregroundStyle(RewindColor.ink)
                            Spacer()
                            Text("\(syncStatus.syncedCount.formatted()) / \(total.formatted())")
                                .font(RewindFont.monoSmallBold)
                                .monospacedDigit()
                                .foregroundStyle(syncStatus.isFullySynced ? BandPaint.green.accent : BandPaint.lead.accent)
                                .contentTransition(.numericText())
                        }
                        Capsule()
                            .fill(RewindColor.surface)
                            .frame(height: 8)
                            .overlay(alignment: .leading) {
                                GeometryReader { proxy in
                                    Capsule()
                                        .fill(syncStatus.isFullySynced ? BandPaint.green.pop : BandPaint.lead.pop)
                                        .frame(width: max(8, proxy.size.width * fraction))
                                        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: fraction)
                                }
                            }
                    }
                    .padding(12)
                    .background(RewindColor.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                VStack(spacing: 0) {
                    infoRow("Username", value: "@\(container.username)", accent: BandPaint.lead.accent)
                    EditorialRule(subtle: true)
                    infoRow(
                        "API Token",
                        value: container.hasAPIToken ? "Stored in Keychain" : "Not set",
                        accent: container.hasAPIToken ? BandPaint.green.accent : nil
                    )
                    EditorialRule(subtle: true)
                    infoRow("Mirrored Scrobbles", value: syncStatus.syncedCount.formatted())
                    EditorialRule(subtle: true)
                    infoRow("Cached Reports", value: "\(container.syncEngine.cachedReportCount)")
                    EditorialRule(subtle: true)
                    infoRow("Sync Transport", value: syncStatus.usesSyncEndpoint ? "Cursor (/api/sync)" : "Auto Incremental (/recent)")
                    if let lastSync = syncStatus.lastSyncedAt {
                        EditorialRule(subtle: true)
                        infoRow("Last Synced", value: RewindFormat.relativeTime(from: lastSync))
                    }
                }

                if let err = syncStatus.lastError {
                    Text(err)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.danger)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RewindColor.danger.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(spacing: 8) {
                    FamilyButton(
                        title: syncStatus.isSyncing ? "Syncing…" : "Sync Now",
                        systemImage: "arrow.clockwise",
                        variant: .primary,
                        isBusy: syncStatus.isSyncing,
                        isEnabled: !container.isDemoMode
                    ) {
                        Task { await container.syncNow(fullResync: false) }
                    }

                    HStack(spacing: 8) {
                        FamilyButton(
                            title: "Re-Sync All",
                            systemImage: "arrow.down.circle",
                            variant: .secondary,
                            isEnabled: !syncStatus.isSyncing && !container.isDemoMode
                        ) {
                            Task { await container.syncNow(fullResync: true, wipeLocalFirst: false) }
                        }

                        FamilyButton(
                            title: "API Token",
                            systemImage: "key.fill",
                            variant: .secondary
                        ) {
                            showTokenTray = true
                        }
                    }
                }
            }
        }
    }

    // MARK: - Apple Music Card

    private func appleMusicCard(apple: Bindable<AppleMusicScrobbler>) -> some View {
        FamilyCard(padding: RewindMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: 14) {
                cardHeader(
                    title: "Apple Music",
                    subtitle: "On-device play count & MusicKit scrobbling",
                    systemImage: "music.note",
                    paint: .red,
                    badge: apple.wrappedValue.authState.rawValue,
                    badgePaint: apple.wrappedValue.authState == .authorized ? .green : .red
                )

                Toggle("Track Apple Music plays", isOn: apple.isEnabled)
                    .font(RewindFont.bodyMedium)
                    .tint(BandPaint.red.pop)
                    .frame(minHeight: RewindMetrics.minTapTarget)

                EditorialRule(subtle: true)

                VStack(spacing: 0) {
                    infoRow("Pending Queue", value: "\(container.syncEngine.pendingCount) queued")
                    if let lastScan = apple.wrappedValue.lastScanAt {
                        EditorialRule(subtle: true)
                        infoRow("Last Scan", value: RewindFormat.relativeTime(from: lastScan))
                    }
                }

                if apple.wrappedValue.authState != .authorized {
                    FamilyButton(title: "Grant Apple Music Access", systemImage: "checkmark.shield", variant: .brand) {
                        Task { _ = await apple.wrappedValue.requestAuthorization() }
                    }
                }

                FamilyButton(
                    title: "Scan & Flush Queue",
                    systemImage: "paperplane.fill",
                    variant: .secondary,
                    isEnabled: apple.wrappedValue.isEnabled && container.hasAPIToken
                ) {
                    Task {
                        _ = await apple.wrappedValue.scanForNewPlays(force: true)
                        _ = await container.syncEngine.flushPendingScrobbles(hasAPIToken: container.hasAPIToken)
                    }
                }

                Text("Queues plays locally and posts to POST /1/submit-listens.")
                    .font(RewindFont.caption)
                    .foregroundStyle(RewindColor.inkSubtle)
            }
        }
    }

    // MARK: - Spotify Card

    private func spotifyCard(spotify: Bindable<SpotifyRemoteTracker>) -> some View {
        FamilyCard(padding: RewindMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: 14) {
                cardHeader(
                    title: "Spotify Live",
                    subtitle: "Foreground Now Playing (scrobbling stays on server)",
                    systemImage: "dot.radiowaves.left.and.right",
                    paint: .green,
                    badge: spotify.wrappedValue.isConnected ? "Connected" : spotify.wrappedValue.statusMessage,
                    badgePaint: spotify.wrappedValue.isConnected ? .green : .lead
                )

                Toggle("Foreground Live Now Playing", isOn: spotify.isEnabled)
                    .font(RewindFont.bodyMedium)
                    .tint(BandPaint.green.pop)
                    .frame(minHeight: RewindMetrics.minTapTarget)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Spotify Client ID")
                        .font(RewindFont.captionMedium)
                        .foregroundStyle(RewindColor.inkMuted)
                    TextField("Paste client ID", text: spotify.clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(RewindFont.monoMetric)
                        .padding(.horizontal, 14)
                        .frame(minHeight: RewindMetrics.minTapTarget)
                        .background(RewindColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                HStack(spacing: 8) {
                    FamilyButton(
                        title: spotify.wrappedValue.hasAccessToken ? "Reconnect" : "Authorize",
                        systemImage: "link",
                        variant: .secondary,
                        isEnabled: !spotify.wrappedValue.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        spotify.wrappedValue.authorizeAndConnect()
                    }

                    if spotify.wrappedValue.hasAccessToken {
                        FamilyButton(title: "Disconnect", variant: .destructive) {
                            spotify.wrappedValue.disconnect(clearCredentials: true)
                        }
                    }
                }

                if let err = spotify.wrappedValue.lastError {
                    Text(err)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.danger)
                }

                Text("Redirect URI: rewind-ios://spotify-callback")
                    .font(RewindFont.monoMicro)
                    .foregroundStyle(RewindColor.inkSubtle)
            }
        }
    }

    // MARK: - Appearance & Cache Card

    private func appearanceCard(app: Bindable<AppContainer>) -> some View {
        FamilyCard(padding: RewindMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: 14) {
                cardHeader(
                    title: "Appearance & Cache",
                    subtitle: "Warm canvas, Bayer dither, and offline covers",
                    systemImage: "paintpalette.fill",
                    paint: .last
                )

                // Inline sliding theme control triggering the signature Bayer pixel flood!
                FamilySegmentedControl(
                    options: RewindAppearance.allCases,
                    selection: Binding {
                        container.appearance
                    } set: { next in
                        let idx = RewindAppearance.allCases.firstIndex(of: next) ?? 1
                        let frac = (CGFloat(idx) + 0.5) / CGFloat(RewindAppearance.allCases.count)
                        let origin = CGPoint(
                            x: themeControlFrame.minX + themeControlFrame.width * frac,
                            y: themeControlFrame.midY
                        )
                        container.changeAppearance(to: next, from: origin)
                    },
                    title: { $0.label },
                    activeFill: RewindColor.primaryAction,
                    activeInk: RewindColor.primaryActionInk
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { themeControlFrame = $0 }

                EditorialRule(subtle: true)

                Toggle("4×4 Bayer Color Dither", isOn: app.bayerDitherEnabled)
                    .font(RewindFont.bodyMedium)
                    .tint(BandPaint.last.pop)
                    .frame(minHeight: RewindMetrics.minTapTarget)

                EditorialRule(subtle: true)

                infoRow(
                    "Artwork Disk Cache",
                    value: ByteCountFormatter.string(fromByteCount: cacheSizeBytes, countStyle: .file)
                )

                FamilyButton(title: "Clear Artwork Cache", systemImage: "trash", variant: .secondary) {
                    Task {
                        await container.artworkCache.clearCache()
                        cacheSizeBytes = await container.artworkCache.diskSizeBytes()
                    }
                }
            }
        }
    }

    // MARK: - Account Card

    private var accountCard: some View {
        FamilyCard(padding: RewindMetrics.cardPadding) {
            VStack(spacing: 10) {
                if !container.isDemoMode {
                    FamilyButton(title: "Rebuild Local Database", systemImage: "arrow.counterclockwise", variant: .secondary) {
                        showRebuildConfirm = true
                    }
                }

                FamilyButton(title: "Switch Server / Sign Out", systemImage: "rectangle.portrait.and.arrow.right", variant: .destructive) {
                    Task { await container.signOut() }
                }
            }
        }
    }

    // MARK: - Floating API Token Tray

    private var tokenTray: some View {
        FamilyTray(
            title: "Rewind API Token",
            subtitle: "Create one in Rewind → Settings → API Tokens",
            systemImage: "key.fill"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                SecureField("Paste ListenBrainz / Rewind token", text: $tokenInput)
                    .font(RewindFont.monoMetric)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(RewindColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                if let tokenStatusMessage {
                    Text(tokenStatusMessage)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.danger)
                }

                FamilyButton(title: "Save Token", systemImage: "checkmark", variant: .primary) {
                    Task {
                        do {
                            try await container.connectAccount(
                                serverURL: container.serverURLString,
                                username: container.username,
                                apiToken: tokenInput
                            )
                            tokenInput = ""
                            tokenStatusMessage = nil
                            showTokenTray = false
                        } catch {
                            tokenStatusMessage = error.localizedDescription
                        }
                    }
                }
            }
        }
        .band(.lead)
    }

    // MARK: - Helpers

    private func cardHeader(
        title: String,
        subtitle: String,
        systemImage: String,
        paint: BandPaint,
        badge: String? = nil,
        badgePaint: BandPaint? = nil
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(paint.soft)
                    .frame(width: 40, height: 40)
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(paint.accent)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(RewindFont.sectionTitle)
                    .foregroundStyle(RewindColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(RewindFont.caption)
                    .foregroundStyle(RewindColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let badge {
                let bp = badgePaint ?? paint
                Text(badge)
                    .font(RewindFont.monoMicroBold)
                    .foregroundStyle(bp.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(bp.soft, in: Capsule())
                    .lineLimit(1)
            }
        }
    }

    private func infoRow(_ title: String, value: String, accent: Color? = nil) -> some View {
        HStack {
            Text(title)
                .font(RewindFont.body)
                .foregroundStyle(RewindColor.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(RewindFont.monoLabel)
                .monospacedDigit()
                .foregroundStyle(accent ?? RewindColor.inkMuted)
                .lineLimit(1)
        }
        .padding(.vertical, 10)
    }

    private func syncBadgeText(_ status: SyncStatus) -> String {
        if container.isDemoMode { return "Demo" }
        if status.isSyncing { return "Syncing" }
        if status.isBackfilling { return "Backfilling" }
        if status.isFullySynced { return "In Sync" }
        return "Ready"
    }
}
