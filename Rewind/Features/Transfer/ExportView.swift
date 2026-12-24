import SwiftUI

/// Send the Apple Music library to the Rewind server, which then puts it into Spotify.
struct ExportView: View {
    @Environment(AppContainer.self) private var container

    var body: some View {
        let export = container.libraryExport

        ScrollView {
            TransferStatus(errorMessage: export.errorMessage) {
                switch export.phase {
                case .idle:
                    TransferExplanation(
                        "Rewind copies your saved songs, the albums you have in full, your favorite artists and "
                            + "the playlists you made. Apple Music is not changed."
                    )
                    if !export.isWorking {
                        TransferAction("Send my library") { export.send() }
                    }
                case let .working(label, done, total):
                    TransferWorking(label: label, done: done, total: total) { export.stop() }
                case let .finished(summary):
                    TransferExplanation(
                        "Sent \(counted(summary.songs, "song")), \(counted(summary.albums, "album")), "
                            + "\(counted(summary.artists, "artist")) and \(counted(summary.playlists, "playlist"))."
                    )
                    TransferExplanation(
                        "Finish on your Rewind website: choose Find on Spotify, then Add to Spotify."
                    )
                    if let url = container.validServerURL?.appending(path: "library") {
                        Link("Open Rewind library", destination: url)
                            .font(RewindFont.bodyMedium)
                            .buttonStyle(.glassProminent)
                            .tint(RewindColor.brand)
                            .controlSize(.large)
                    }
                    TagButton(title: "Send again") { export.send() }
                }
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("Send to Spotify")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func counted(_ count: Int, _ noun: String) -> String {
        "\(count.formatted()) \(noun)\(count == 1 ? "" : "s")"
    }
}
