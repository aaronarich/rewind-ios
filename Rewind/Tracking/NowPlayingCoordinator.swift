import Foundation
import Observation

/// Merges live playback signals into a single unified Now Playing stream:
/// 1. Foreground Spotify live (`SpotifyRemoteTracker`) when actively playing.
/// 2. Foreground local Apple Music (`AppleMusicScrobbler`) when actively playing.
/// 3. Rewind server `/api/users/{username}/now-playing` polled every 5s while foregrounded.
@MainActor
@Observable
final class NowPlayingCoordinator {
    private(set) var serverTrack: NowPlayingTrack?
    private(set) var lastReportedAppleMusicKey: String?
    /// Invoked whenever a playing track finishes or changes so `AppContainer` can pull the fresh scrobble.
    var onTrackTransition: (() -> Void)?

    private let apiClient: RewindAPIClient
    private let appleMusic: AppleMusicScrobbler
    private let spotifyRemote: SpotifyRemoteTracker
    private var pollTask: Task<Void, Never>?
    private var lastObservedTrackKey: String?

    init(
        apiClient: RewindAPIClient,
        appleMusic: AppleMusicScrobbler,
        spotifyRemote: SpotifyRemoteTracker
    ) {
        self.apiClient = apiClient
        self.appleMusic = appleMusic
        self.spotifyRemote = spotifyRemote
    }

    var activeTrack: NowPlayingTrack? {
        if let spotify = spotifyRemote.currentTrack, !spotify.isPaused {
            return spotify
        }
        if let apple = appleMusic.liveTrack, !apple.isPaused {
            return apple
        }
        if let serverTrack {
            if let expiresAt = serverTrack.expiresAt, expiresAt < .now {
                return spotifyRemote.currentTrack
            }
            return serverTrack
        }
        return spotifyRemote.currentTrack
    }

    func startForegroundPolling(username: String, hasAPIToken: Bool) {
        stopPolling()
        guard !username.isEmpty else { return }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollOnce(username: username, hasAPIToken: hasAPIToken)
                // Server caches /now-playing for 10s, so polling faster wastes battery and rate-limit quota.
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func pollOnce(username: String, hasAPIToken: Bool) async {
        // If local Apple Music is actively playing and we have a token, notify Rewind's `playing_now`.
        if hasAPIToken, let appleTrack = appleMusic.liveTrack {
            let key = "\(appleTrack.artistName)|\(appleTrack.trackName)"
            if lastReportedAppleMusicKey != key {
                lastReportedAppleMusicKey = key
                try? await apiClient.submitPlayingNow(appleTrack)
            }
        }

        do {
            let response = try await apiClient.fetchNowPlaying(username: username)
            let next = response.playing ? response.track?.toDomain() : nil
            // @Observable notifies on every assignment, so only write when the track actually changed;
            // otherwise the whole tab shell re-renders every 5 seconds for nothing.
            if serverTrack != next {
                let previousKey = lastObservedTrackKey
                let nextKey = next.map { "\($0.artistName)|\($0.trackName)" }
                serverTrack = next
                lastObservedTrackKey = nextKey
                // A previous track just finished or changed -> nudge a lightweight sync.
                if previousKey != nil, previousKey != nextKey {
                    onTrackTransition?()
                }
            }
        } catch {
            // Preserve last known state quietly on brief network hiccups.
        }
    }
}
