import Foundation
import AuthenticationServices
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Shows the system's sign-in sheet and waits for it to come back to the
/// app's URL scheme. The sheet is the system browser, not a web view inside
/// the app, which Google requires and which lets a reader reuse a session
/// they already have in Safari.
final class WebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// Opens `url` and returns the URL the sheet finished on.
    func start(url: URL, callbackScheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callback: .customScheme(callbackScheme)
            ) { callbackURL, error in
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if let error = error as? ASWebAuthenticationSessionError,
                          error.code == .canceledLogin {
                    continuation.resume(throwing: SignInError.cancelled)
                } else {
                    continuation.resume(
                        throwing: SignInError.failed(error?.localizedDescription ?? "No reply.")
                    )
                }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() {
                // The handler is not called when the sheet never opens.
                continuation.resume(throwing: SignInError.failed("The sign-in sheet couldn't open."))
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(macOS)
        return NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
        #else
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.compactMap(\.keyWindow).first ?? ASPresentationAnchor()
        #endif
    }
}
