import Foundation
import Testing
@testable import Rewind

@Suite("AppleMusicDiffEngine Tests")
struct AppleMusicDiffTests {
    @Test("Baseline pass saves snapshots without scrobbling historical plays")
    func baselinePassDoesNotScrobble() {
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let items = [
            AppleMusicDiffEngine.LibraryItemInput(
                persistentID: "1001",
                artistName: "Radiohead",
                trackName: "Nude",
                releaseName: "In Rainbows",
                durationMs: 255_000,
                playCount: 42,
                lastPlayedAt: now.addingTimeInterval(-300)
            ),
        ]

        let result = AppleMusicDiffEngine.diff(previous: [:], current: items, isBaselinePass: true, now: now)
        #expect(result.listens.isEmpty)
        #expect(result.updatedSnapshots.count == 1)
        #expect(result.updatedSnapshots[0].playCount == 42)
    }

    @Test("Incremental diff detects multiple plays and spaces timestamps by track duration")
    func playCountIncrementSpacesTimestamps() {
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let prev = [
            "1001": AppleMusicSnapshot(
                persistentID: "1001",
                artistName: "Radiohead",
                trackName: "Nude",
                releaseName: "In Rainbows",
                playCount: 5,
                lastPlayedAt: now.addingTimeInterval(-7200)
            ),
        ]

        let current = [
            AppleMusicDiffEngine.LibraryItemInput(
                persistentID: "1001",
                artistName: "Radiohead",
                trackName: "Nude",
                releaseName: "In Rainbows",
                durationMs: 255_000,
                playCount: 7,
                lastPlayedAt: now
            ),
        ]

        let result = AppleMusicDiffEngine.diff(previous: prev, current: current, isBaselinePass: false, now: now)
        #expect(result.listens.count == 2)
        #expect(result.listens[0].source == "apple_music")
        #expect(result.listens[0].playedAt == now)
        #expect(result.listens[1].playedAt == now.addingTimeInterval(-255))
    }

    @Test("Newly added track played within 24h is scrobbled while older pre-existing tracks are ignored")
    func newlyAddedTrackWindow() {
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let current = [
            AppleMusicDiffEngine.LibraryItemInput(
                persistentID: "recent-1",
                artistName: "Four Tet",
                trackName: "Love Cry",
                releaseName: "There Is Love in You",
                durationMs: 553_000,
                playCount: 1,
                lastPlayedAt: now.addingTimeInterval(-600)
            ),
            AppleMusicDiffEngine.LibraryItemInput(
                persistentID: "ancient-2",
                artistName: "Aphex Twin",
                trackName: "Xtal",
                releaseName: "SAW 85-92",
                durationMs: 294_000,
                playCount: 12,
                lastPlayedAt: now.addingTimeInterval(-5 * 86_400)
            ),
        ]

        let result = AppleMusicDiffEngine.diff(previous: [:], current: current, isBaselinePass: false, now: now)
        #expect(result.listens.count == 1)
        #expect(result.listens[0].trackName == "Love Cry")
    }
}
