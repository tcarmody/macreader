import Combine
import Foundation

/// Whether any request is currently waiting out a backend outage.
///
/// The hosted backend keeps its data on a Railway volume, so a redeploy stops
/// the old container before the new one is ready: for up to a minute or so
/// every request gets a 502. `APIClient` retries through that window and
/// reports here, so the UI can say what's happening instead of showing an
/// error for each failed request.
@MainActor
final class BackendReconnectState: ObservableObject {
    static let shared = BackendReconnectState()

    /// True while at least one request is retrying.
    @Published private(set) var isReconnecting = false

    private var retryingRequests = 0

    func begin() {
        retryingRequests += 1
        isReconnecting = true
    }

    func end() {
        retryingRequests = max(0, retryingRequests - 1)
        isReconnecting = retryingRequests > 0
    }
}

/// Which failures mean "the backend is restarting, try again shortly".
enum TransientBackendFailure {
    /// Gateway errors from Railway's edge while the app isn't answering.
    static let statusCodes: Set<Int> = [502, 503, 504]

    static let urlErrorCodes: Set<URLError.Code> = [
        .cannotConnectToHost,
        .networkConnectionLost,
        .timedOut,
    ]

    static func isTransient(statusCode: Int) -> Bool {
        statusCodes.contains(statusCode)
    }

    static func isTransient(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        return urlErrorCodes.contains(urlError.code)
    }
}
