import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import UIKit

#if canImport(SpotifyiOS)
import SpotifyiOS
#endif

/// Foreground-only Spotify live Now Playing tracker.
///
/// Design notes:
/// - iOS disconnects `SPTAppRemote` ~30s after backgrounding, so Rewind's server-side Spotify poller
///   remains the reliable source of truth for scrobbling.
/// - While Rewind iOS is in the **foreground**, this tracker gives instantaneous Now Playing updates:
///   1. If `SpotifyiOS.xcframework` is linked, uses native `SPTAppRemote` IPC directly to the Spotify app.
///   2. Otherwise (or on Simulator), supports optional Spotify OAuth PKCE foreground live playback
///      via `GET https://api.spotify.com/v1/me/player/currently-playing`, pausing immediately on background.
@MainActor
@Observable
final class SpotifyRemoteTracker: NSObject {
    static let redirectURI = "rewind-ios://spotify-callback"
    static let scopes = "app-remote-control user-read-currently-playing user-read-playback-state"

    var clientID: String {
        didSet {
            UserDefaults.standard.set(clientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "rewind_spotify_client_id")
        }
    }

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "rewind_spotify_foreground_enabled")
            if !isEnabled {
                disconnect()
            }
        }
    }

    private(set) var isConnected: Bool = false
    private(set) var currentTrack: NowPlayingTrack?
    private(set) var statusMessage: String = "Inactive"
    private(set) var lastError: String?

    var hasNativeSDKLinked: Bool {
        #if canImport(SpotifyiOS)
        true
        #else
        false
        #endif
    }

    var hasAccessToken: Bool {
        keychain.get(.spotifyAccessToken) != nil
    }

    private let keychain: KeychainStore
    private var foregroundPollTask: Task<Void, Never>?
    private var pkceVerifier: String?
    private var authSession: ASWebAuthenticationSession?

    #if canImport(SpotifyiOS)
    private var appRemote: SPTAppRemote?
    #endif

    init(keychain: KeychainStore) {
        self.keychain = keychain
        self.clientID = UserDefaults.standard.string(forKey: "rewind_spotify_client_id") ?? ""
        self.isEnabled = UserDefaults.standard.bool(forKey: "rewind_spotify_foreground_enabled")
        super.init()
    }

    // MARK: - Foreground Lifecycle

    func handleSceneBecameActive() {
        guard isEnabled, !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        #if canImport(SpotifyiOS)
        connectNativeAppRemote()
        #else
        if hasAccessToken {
            startForegroundWebAPIPolling()
        }
        #endif
    }

    func handleSceneLeftForeground() {
        // Explicitly drop Spotify connections on background to avoid dead sockets and wasted battery.
        disconnect(clearCredentials: false)
    }

    func disconnect(clearCredentials: Bool = false) {
        foregroundPollTask?.cancel()
        foregroundPollTask = nil
        #if canImport(SpotifyiOS)
        if let appRemote, appRemote.isConnected {
            appRemote.disconnect()
        }
        #endif
        if clearCredentials {
            keychain.delete(.spotifyAccessToken)
            keychain.delete(.spotifyRefreshToken)
        }
        isConnected = false
        currentTrack = nil
        statusMessage = isEnabled ? "Paused in background" : "Inactive"
    }

    // MARK: - OAuth PKCE / App Remote Connect

    func authorizeAndConnect() {
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            lastError = "Enter your Spotify Client ID first."
            return
        }
        lastError = nil

        #if canImport(SpotifyiOS)
        connectNativeAppRemote(triggerAuthIfNeeded: true)
        #else
        startPKCEWebAuth(clientID: trimmedID)
        #endif
    }

    func handleIncomingURL(_ url: URL) -> Bool {
        guard url.scheme == "rewind-ios" else { return false }
        #if canImport(SpotifyiOS)
        if let appRemote, let params = appRemote.authorizationParameters(from: url) {
            if let token = params[SPTAppRemoteAccessTokenKey] {
                keychain.set(token, for: .spotifyAccessToken)
                appRemote.connectionParameters.accessToken = token
                appRemote.connect()
                return true
            } else if let errorDesc = params[SPTAppRemoteErrorDescriptionKey] {
                lastError = errorDesc
                return true
            }
        }
        #endif
        return false
    }

    // MARK: - Native Spotify App Remote SDK (active when SpotifyiOS.xcframework is linked)

    #if canImport(SpotifyiOS)
    private func connectNativeAppRemote(triggerAuthIfNeeded: Bool = false) {
        guard let redirectURL = URL(string: Self.redirectURI) else { return }
        let config = SPTConfiguration(clientID: clientID, redirectURL: redirectURL)
        let remote = appRemote ?? SPTAppRemote(configuration: config, logLevel: .none)
        remote.delegate = self
        if let token = keychain.get(.spotifyAccessToken) {
            remote.connectionParameters.accessToken = token
        }
        appRemote = remote

        if remote.connectionParameters.accessToken != nil {
            remote.connect()
            statusMessage = "Connecting to Spotify app…"
        } else if triggerAuthIfNeeded {
            remote.authorizeAndPlayURI("")
            statusMessage = "Authorizing via Spotify app…"
        }
    }
    #endif

    // MARK: - Foreground-Only Spotify Web API (PKCE fallback when SDK binary isn't linked)

    private func startPKCEWebAuth(clientID: String) {
        let verifier = Self.generateCodeVerifier()
        pkceVerifier = verifier
        let challenge = Self.codeChallenge(for: verifier)

        var comps = URLComponents(string: "https://accounts.spotify.com/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: "user-read-currently-playing user-read-playback-state"),
        ]
        guard let authURL = comps.url else { return }

        let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: "rewind-ios") { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.lastError = error.localizedDescription
                    return
                }
                guard let callbackURL,
                      let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems,
                      let code = items.first(where: { $0.name == "code" })?.value
                else {
                    self.lastError = "Spotify did not return an authorization code."
                    return
                }
                await self.exchangePKCECode(code, clientID: clientID)
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        authSession = session
        session.start()
    }

    private func exchangePKCECode(_ code: String, clientID: String) async {
        guard let verifier = pkceVerifier,
              let url = URL(string: "https://accounts.spotify.com/api/token")
        else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let pairs = [
            "grant_type=authorization_code",
            "code=\(code)",
            "redirect_uri=\(Self.redirectURI.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? Self.redirectURI)",
            "client_id=\(clientID)",
            "code_verifier=\(verifier)",
        ]
        request.httpBody = Data(pairs.joined(separator: "&").utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                lastError = "Spotify token exchange failed."
                return
            }
            let decoded = try JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
            keychain.set(decoded.accessToken, for: .spotifyAccessToken)
            if let refresh = decoded.refreshToken {
                keychain.set(refresh, for: .spotifyRefreshToken)
            }
            isEnabled = true
            startForegroundWebAPIPolling()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func startForegroundWebAPIPolling() {
        foregroundPollTask?.cancel()
        isConnected = true
        statusMessage = "Foreground live sync active"
        foregroundPollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollSpotifyWebCurrentlyPlaying()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func pollSpotifyWebCurrentlyPlaying() async {
        guard let token = keychain.get(.spotifyAccessToken),
              let url = URL(string: "https://api.spotify.com/v1/me/player/currently-playing")
        else { return }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }
            if http.statusCode == 204 {
                currentTrack = nil
                return
            }
            if http.statusCode == 401 {
                if await refreshAccessToken() {
                    await pollSpotifyWebCurrentlyPlaying()
                } else {
                    isConnected = false
                    statusMessage = "Reconnect required"
                }
                return
            }
            guard (200..<300).contains(http.statusCode) else { return }
            let decoded = try JSONDecoder().decode(SpotifyCurrentlyPlayingResponse.self, from: data)
            guard let item = decoded.item else {
                currentTrack = nil
                return
            }
            let artistNames = item.artists.map(\.name).joined(separator: ", ")
            currentTrack = NowPlayingTrack(
                artistName: artistNames,
                trackName: item.name,
                releaseName: item.album.name,
                durationMs: item.durationMs,
                progressMs: decoded.progressMs,
                source: "spotify",
                artworkURL: item.album.images.first?.url,
                startedAt: decoded.progressMs.map { Date().addingTimeInterval(-Double($0) / 1000.0) },
                expiresAt: nil,
                isPaused: !decoded.isPlaying,
                origin: .spotifyWebAPI
            )
            isConnected = true
            statusMessage = decoded.isPlaying ? "Live from Spotify" : "Spotify paused"
        } catch {
            // Keep silent on transient foreground network drops.
        }
    }

    private func refreshAccessToken() async -> Bool {
        guard let refreshToken = keychain.get(.spotifyRefreshToken),
              let url = URL(string: "https://accounts.spotify.com/api/token")
        else { return false }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "grant_type=refresh_token&refresh_token=\(refreshToken)&client_id=\(clientID)"
        request.httpBody = Data(body.utf8)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
        else { return false }

        keychain.set(decoded.accessToken, for: .spotifyAccessToken)
        if let nextRefresh = decoded.refreshToken {
            keychain.set(nextRefresh, for: .spotifyRefreshToken)
        }
        return true
    }

    private static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension SpotifyRemoteTracker: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
                return keyWindow
            }
            if let firstWindow = scenes.flatMap(\.windows).first {
                return firstWindow
            }
            return UIWindow(windowScene: scenes[0])
        }
    }
}

#if canImport(SpotifyiOS)
extension SpotifyRemoteTracker: SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
    nonisolated func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        Task { @MainActor in
            self.isConnected = true
            self.statusMessage = "Connected via Spotify App Remote"
            appRemote.playerAPI?.delegate = self
            appRemote.playerAPI?.subscribe(toPlayerState: { _, error in
                if let error {
                    Task { @MainActor in self.lastError = error.localizedDescription }
                }
            })
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        Task { @MainActor in
            self.isConnected = false
            self.currentTrack = nil
            self.statusMessage = "Spotify app not active"
            self.lastError = error?.localizedDescription
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        Task { @MainActor in
            self.isConnected = false
            self.currentTrack = nil
            self.statusMessage = "Disconnected"
        }
    }

    nonisolated func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
        let track = playerState.track
        let model = NowPlayingTrack(
            artistName: track.artist.name,
            trackName: track.name,
            releaseName: track.album.name,
            durationMs: Int64(track.duration),
            progressMs: Int64(playerState.playbackPosition),
            source: "spotify",
            artworkURL: nil,
            startedAt: Date().addingTimeInterval(-Double(playerState.playbackPosition) / 1000.0),
            expiresAt: nil,
            isPaused: playerState.isPaused,
            origin: .spotifyAppRemote
        )
        Task { @MainActor in
            self.currentTrack = model
            self.statusMessage = playerState.isPaused ? "Spotify paused" : "Live via App Remote"
        }
    }
}
#endif

// MARK: - Spotify Web API DTOs

private struct SpotifyTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

private struct SpotifyCurrentlyPlayingResponse: Decodable {
    let isPlaying: Bool
    let progressMs: Int64?
    let item: SpotifyTrackItem?

    enum CodingKeys: String, CodingKey {
        case isPlaying = "is_playing"
        case progressMs = "progress_ms"
        case item
    }
}

private struct SpotifyTrackItem: Decodable {
    let name: String
    let durationMs: Int64
    let artists: [SpotifyArtistItem]
    let album: SpotifyAlbumItem

    enum CodingKeys: String, CodingKey {
        case name, artists, album
        case durationMs = "duration_ms"
    }
}

private struct SpotifyArtistItem: Decodable {
    let name: String
}

private struct SpotifyAlbumItem: Decodable {
    let name: String
    let images: [SpotifyImageItem]
}

private struct SpotifyImageItem: Decodable {
    let url: String
}
