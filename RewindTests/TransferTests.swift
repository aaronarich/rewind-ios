import Foundation
import Testing
@testable import Rewind

@Suite("Apple Music transfer")
struct TransferTests {
    @Test("Remaster and guest labels are ignored, but live versions are not")
    func titles() {
        #expect(TransferText.normalized("Come Together - Remastered 2019") == "come together")
        #expect(TransferText.normalized("Come Together (2019 Remaster)") == "come together")
        #expect(TransferText.normalized("Stay (feat. Mikky Ekko)") == "stay")
        #expect(TransferText.normalized("Creep (Live)") != TransferText.normalized("Creep"))
    }

    @Test("Title and artist must both agree")
    func matching() {
        #expect(TransferText.matches(title: "Halo", artist: "Beyoncé", wantedTitle: "halo", wantedArtist: "Beyonce"))
        #expect(TransferText.matches(title: "Song", artist: "A, B & C", wantedTitle: "Song", wantedArtist: "B"))
        #expect(!TransferText.matches(title: "Halo", artist: "Someone Else", wantedTitle: "Halo", wantedArtist: "Beyoncé"))
    }

    @Test("Resuming adds only what is left, keeping intended repeats")
    func resume() {
        #expect(TransferProgress.remaining(wanted: ["a", "b", "a", "c"], added: ["a", "b"]) == ["a", "c"])
        #expect(TransferProgress.remaining(wanted: ["a"], added: ["a"]).isEmpty)
    }

    @Test("Progress survives a relaunch")
    func persistence() throws {
        let store = TransferProgressStore(url: URL.temporaryDirectory.appending(path: "\(UUID()).json"))
        var progress = TransferProgress()
        progress.matches["isrc:X"] = "123"
        progress.playlists["abc"] = .init(appleID: "p.1", addedSongIDs: ["123"])
        try store.save(progress)
        #expect(store.load() == progress)
    }
}
