import Foundation
import MusicKit

/// The real Apple Music API. MusicKit adds the developer token and the user's token to each request.
struct MusicKitAppleMusic: AppleMusicHTTP {
    func readiness() async -> AppleMusicReadiness {
        guard await MusicAuthorization.request() == .authorized else { return .notAuthorized }
        // If the check itself fails, let the first request say what is wrong.
        if let subscription = try? await MusicSubscription.current, !subscription.hasCloudLibraryEnabled {
            return .noSyncLibrary
        }
        return .ready
    }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let response = try await MusicDataRequest(urlRequest: request).response()
            return (response.data, response.urlResponse.statusCode)
        } catch let error as MusicDataRequest.Error {
            return (Data(), error.status)
        } catch let error as MusicTokenRequestError {
            throw AppleMusicTokenError(reason: error)
        }
    }
}

/// MusicKit could not get the tokens every request needs. Says what to change.
struct AppleMusicTokenError: LocalizedError {
    let reason: MusicTokenRequestError

    var errorDescription: String? {
        switch reason {
        case .developerTokenRequestFailed:
            "Apple would not let this app use Apple Music. Check that MusicKit is switched on "
                + "for the app's ID in the Apple Developer portal, under App Services."
        case .privacyAcknowledgementRequired:
            "Open the Music app, accept Apple's latest privacy terms, then try again."
        case .userNotSignedIn:
            "Sign in to Apple Music on this iPhone, then try again."
        case .permissionDenied, .userTokenRevoked:
            "Allow Rewind to use Apple Music in Settings, then try again."
        default:
            "Apple Music could not confirm your account. Try again in a moment."
        }
    }
}
