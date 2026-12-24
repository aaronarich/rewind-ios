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
        }
    }
}
