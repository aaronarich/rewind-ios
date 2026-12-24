import SwiftUI

/// Move the Spotify snapshot held on the Rewind server into Apple Music.
struct TransferView: View {
    @Environment(AppContainer.self) private var container

    var body: some View {
        let transfer = container.libraryTransfer

        ScrollView {
            LazyVStack(spacing: 0) {
                status(transfer)

                if transfer.phase == .matched || transfer.phase == .finished {
                    summary(transfer)
                    missingList(transfer)
                }
            }
            .padding(.bottom, 32)
        }
        .background(RewindColor.paper)
        .navigationTitle("Apple Music")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func status(_ transfer: AppleMusicTransfer) -> some View {
        VStack(spacing: 16) {
            if let error = transfer.errorMessage {
                Text(error)
                    .font(RewindFont.body)
                    .foregroundStyle(RewindColor.danger)
                    .multilineTextAlignment(.center)
            }

            switch transfer.phase {
            case .idle:
                explanation("First Rewind finds your songs in Apple Music. Nothing is added until you say so.")
                if !transfer.isWorking {
                    action("Find my songs") { transfer.match() }
                }
            case let .working(label, done, total):
                DitherLoader(size: 36)
                Text(total > 0 ? "\(label) \(done) of \(total)" : label)
                    .font(RewindFont.monoLabel)
                    .monospacedDigit()
                    .foregroundStyle(RewindColor.inkMuted)
                explanation("Keep Rewind open. If you leave, you can carry on later from where it stopped.")
                TagButton(title: "Stop") { transfer.stop() }
            case .matched:
                explanation("Check what was not found below, then add the rest.")
                action("Add to Apple Music") { transfer.add() }
                TagButton(title: "Find again") { transfer.match() }
            case .finished:
                explanation(
                    transfer.failedCount == 0
                        ? "Done. Apple Music may take a few minutes to show everything."
                        : "Finished, but \(transfer.failedCount) could not be added. Add again to retry them."
                )
                action("Add again") { transfer.add() }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(RewindMetrics.gutter)
        .padding(.vertical, 16)
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(RewindFont.body)
            .foregroundStyle(RewindColor.inkMuted)
            .multilineTextAlignment(.center)
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(title, action: perform)
            .font(RewindFont.bodyMedium)
            .buttonStyle(.glassProminent)
            .tint(RewindColor.brand)
            .controlSize(.large)
    }

    @ViewBuilder
    private func summary(_ transfer: AppleMusicTransfer) -> some View {
        EditorialRule()
        MetricStrip(items: [
            .init(label: "Songs", value: transfer.songCount.formatted()),
            .init(label: "Albums", value: transfer.albumCount.formatted()),
            .init(label: "Playlists", value: transfer.playlists.filter(\.readable).count.formatted()),
            .init(label: "Not found", value: transfer.missing.count.formatted(), accent: true),
        ])
        EditorialRule()

        let skipped = transfer.playlists.filter { !$0.readable }
        if !skipped.isEmpty {
            note("Spotify does not share the songs in playlists you follow but do not own: "
                + skipped.map(\.name).joined(separator: ", "))
        }
        if transfer.artistCount > 0 {
            note("Apple Music does not let apps follow artists, so your \(transfer.artistCount) followed artists stay behind.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(RewindFont.caption)
            .foregroundStyle(RewindColor.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(RewindMetrics.gutter)
    }

    @ViewBuilder
    private func missingList(_ transfer: AppleMusicTransfer) -> some View {
        if !transfer.missing.isEmpty {
            SectionBandHeader(title: "Not found", trailingLabel: "\(transfer.missing.count)")
            ForEach(transfer.missing) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(RewindFont.bodyMedium)
                        .foregroundStyle(RewindColor.ink)
                    Text([item.artistName, item.albumName].compactMap(\.self).joined(separator: " · "))
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RewindMetrics.gutter)
                .padding(.vertical, RewindMetrics.rowPadding)
                EditorialRule(subtle: true)
            }
        }
    }
}
