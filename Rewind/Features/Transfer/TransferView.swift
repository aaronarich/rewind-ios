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

    private func status(_ transfer: AppleMusicTransfer) -> some View {
        TransferStatus(errorMessage: transfer.errorMessage) {
            switch transfer.phase {
            case .idle:
                TransferExplanation("First Rewind finds your songs in Apple Music. Nothing is added until you say so.")
                if !transfer.isWorking {
                    TransferAction("Find my songs") { transfer.match() }
                }
            case let .working(label, done, total):
                TransferWorking(label: label, done: done, total: total) { transfer.stop() }
            case .matched:
                TransferExplanation("Check what was not found below, then add the rest.")
                TransferAction("Add to Apple Music") { transfer.add() }
                TagButton(title: "Find again") { transfer.match() }
            case .finished:
                TransferExplanation(
                    transfer.failedCount == 0
                        ? "Done. Apple Music may take a few minutes to show everything."
                        : "Finished, but \(transfer.failedCount) could not be added. Add again to retry them."
                )
                TransferAction("Add again") { transfer.add() }
            }
        }
    }

    @ViewBuilder
    private func summary(_ transfer: AppleMusicTransfer) -> some View {
        EditorialRule()
        MetricStrip(items: [
            .init(label: "Songs", value: transfer.songCount.formatted()),
            .init(label: "Albums", value: transfer.albumCount.formatted()),
            .init(label: "Artists", value: transfer.artistCount.formatted()),
        ])
        EditorialRule()
        MetricStrip(items: [
            .init(label: "Playlists", value: transfer.playlists.filter(\.readable).count.formatted()),
            .init(label: "Not found", value: transfer.missing.count.formatted(), accent: true),
        ])
        EditorialRule()

        if transfer.artistCount > 0 {
            note("The artists you follow become favorites in Apple Music.")
        }
        let skipped = transfer.playlists.filter { !$0.readable }
        if !skipped.isEmpty {
            note("Spotify does not share the songs in playlists you follow but do not own: "
                + skipped.map(\.name).joined(separator: ", "))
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
