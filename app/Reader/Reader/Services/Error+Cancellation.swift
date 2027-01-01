import Foundation

extension Error {
    /// True when this error means "the work was cancelled", not "the work failed".
    ///
    /// Debounced search cancels the in-flight request on every keystroke, so
    /// correcting a typo routinely lands here. Cancellation is the system doing
    /// what we asked and must never reach the user as an error.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let urlError = self as? URLError { return urlError.code == .cancelled }

        let nsError = self as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    /// True when the request never reached the backend: no network, or no
    /// route to the host. The backend's own errors are not this.
    var isOffline: Bool {
        guard let urlError = self as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .timedOut,
             .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }
}
