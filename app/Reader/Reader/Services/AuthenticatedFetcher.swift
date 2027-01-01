import Foundation
import WebKit

/// Configuration for AuthenticatedFetcher
struct AuthenticatedFetcherConfig: Sendable {
    /// Timeout in seconds for page load
    var timeout: TimeInterval

    /// Additional time to wait after page load for JS rendering
    var postLoadDelay: TimeInterval

    /// Whether to scroll page to trigger lazy loading
    var scrollToLoadContent: Bool

    /// Number of scroll iterations to perform
    var scrollIterations: Int

    /// Delay between scroll iterations
    var scrollDelay: TimeInterval

    init(timeout: TimeInterval = 45,
         postLoadDelay: TimeInterval = 2.0,
         scrollToLoadContent: Bool = true,
         scrollIterations: Int = 3,
         scrollDelay: TimeInterval = 0.5) {
        self.timeout = timeout
        self.postLoadDelay = postLoadDelay
        self.scrollToLoadContent = scrollToLoadContent
        self.scrollIterations = scrollIterations
        self.scrollDelay = scrollDelay
    }

    nonisolated static let `default` = AuthenticatedFetcherConfig()
}

/// Fetches web pages using WKWebView with persistent cookie storage.
/// The app maintains its own session - users need to log in once via the app's WebView.
///
/// Note: Safari's cookies cannot be accessed by other apps, on the Mac or on iOS.
/// Instead, this uses a persistent WKWebsiteDataStore that preserves cookies across app launches.
@MainActor
final class AuthenticatedFetcher: NSObject {

    /// Shared data store that persists cookies across fetches
    /// Using .default() persists cookies to disk for this app
    private static let sharedDataStore = WKWebsiteDataStore.default()

    /// Result of an authenticated fetch operation
    struct FetchResult {
        let html: String
        let finalURL: URL
        let success: Bool
        let error: String?
    }

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<FetchResult, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var config: AuthenticatedFetcherConfig

    nonisolated init(config: AuthenticatedFetcherConfig = .default) {
        self.config = config
        super.init()
    }

    /// Fetch a URL using the app's persistent cookie store
    /// - Parameter url: The URL to fetch
    /// - Returns: FetchResult containing the page HTML or error
    ///
    /// Note: If you need to access a paywalled site, first use `createLoginWebView()`
    /// to get a WebView where you can log in. The session will persist.
    func fetch(url: URL) async -> FetchResult {
        // Clean up any previous state
        cleanup()

        return await withCheckedContinuation { continuation in
            self.continuation = continuation

            // Create WebView configuration with shared persistent data store
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = Self.sharedDataStore

            // Set preferences
            let preferences = WKWebpagePreferences()
            preferences.allowsContentJavaScript = true
            configuration.defaultWebpagePreferences = preferences

            // Create the web view (hidden, not added to any view hierarchy)
            let webView = Self.makeWebView(frame: Self.pageFrame, configuration: configuration)
            webView.navigationDelegate = self

            self.webView = webView

            // Set up timeout
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(self?.config.timeout ?? 30) * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.handleTimeout()
            }

            // Start loading
            let request = URLRequest(url: url)
            webView.load(request)
        }
    }

    /// Create a WKWebView that can be displayed for user login.
    /// The WebView shares the same cookie store, so logging in here
    /// will make authenticated fetches work.
    static func createLoginWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = sharedDataStore

        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = preferences

        let webView = makeWebView(frame: .zero, configuration: configuration)

        return webView
    }

    /// Sites treat an embedded web view differently from the browser (some
    /// refuse sign-in outright), so both web views name the platform's Safari.
    /// The login view and the hidden fetch must agree, or a site may not
    /// honor the session.
    private static func makeWebView(frame: CGRect, configuration: WKWebViewConfiguration) -> WKWebView {
        #if os(macOS)
        let webView = WKWebView(frame: frame, configuration: configuration)
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        return webView
        #else
        // The system fills in the device and OS; this adds Safari's suffix,
        // and sites serve the page laid out for a phone or tablet. A web
        // view copies its configuration, so this is set before it is made.
        configuration.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        return WKWebView(frame: frame, configuration: configuration)
        #endif
    }

    /// The hidden page's size: a desktop window on the Mac, a phone elsewhere.
    private static var pageFrame: CGRect {
        #if os(macOS)
        CGRect(x: 0, y: 0, width: 1280, height: 800)
        #else
        CGRect(x: 0, y: 0, width: 430, height: 932)
        #endif
    }

    /// Check if we have any cookies for a given domain
    static func hasCookies(for domain: String) async -> Bool {
        let cookies = await sharedDataStore.httpCookieStore.allCookies()
        return cookies.contains { $0.domain.contains(domain) }
    }

    /// Clear all cookies (useful for "log out" functionality)
    static func clearAllCookies() async {
        let cookies = await sharedDataStore.httpCookieStore.allCookies()
        for cookie in cookies {
            await sharedDataStore.httpCookieStore.deleteCookie(cookie)
        }
    }

    private func handleTimeout() {
        guard let continuation = self.continuation else { return }
        self.continuation = nil

        let result = FetchResult(
            html: "",
            finalURL: webView?.url ?? URL(string: "about:blank")!,
            success: false,
            error: "Request timed out after \(Int(config.timeout)) seconds"
        )

        cleanup()
        continuation.resume(returning: result)
    }

    private func cleanup() {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
    }

    private func extractHTML() {
        guard let continuation = self.continuation, webView != nil else { return }
        self.continuation = nil

        Task { [weak self] in
            guard let self = self, self.webView != nil else {
                continuation.resume(returning: FetchResult(
                    html: "",
                    finalURL: URL(string: "about:blank")!,
                    success: false,
                    error: "WebView was deallocated"
                ))
                return
            }

            // Scroll the page to trigger lazy loading of content
            if self.config.scrollToLoadContent, let webView = self.webView {
                await self.scrollToLoadAllContent(webView: webView)
            }

            // Wait for any final JavaScript to execute
            try? await Task.sleep(nanoseconds: UInt64(self.config.postLoadDelay * 1_000_000_000))

            guard let webView = self.webView else {
                continuation.resume(returning: FetchResult(
                    html: "",
                    finalURL: URL(string: "about:blank")!,
                    success: false,
                    error: "WebView was deallocated"
                ))
                return
            }

            // Extract the full document HTML
            let js = "document.documentElement.outerHTML"

            do {
                let html = try await webView.evaluateJavaScript(js) as? String ?? ""
                let finalURL = webView.url ?? URL(string: "about:blank")!

                self.cleanup()

                continuation.resume(returning: FetchResult(
                    html: html,
                    finalURL: finalURL,
                    success: !html.isEmpty,
                    error: html.isEmpty ? "No HTML content extracted" : nil
                ))
            } catch {
                self.cleanup()

                continuation.resume(returning: FetchResult(
                    html: "",
                    finalURL: webView.url ?? URL(string: "about:blank")!,
                    success: false,
                    error: "Failed to extract HTML: \(error.localizedDescription)"
                ))
            }
        }
    }

    /// Scroll down the page to trigger lazy loading of content
    private func scrollToLoadAllContent(webView: WKWebView) async {
        // JavaScript to scroll incrementally through the page
        // This simulates user scrolling which triggers lazy loading better than jumping to bottom
        let incrementalScrollScript = """
            (function() {
                const viewportHeight = window.innerHeight;
                const docHeight = Math.max(
                    document.body.scrollHeight,
                    document.documentElement.scrollHeight
                );
                const currentScroll = window.scrollY;
                const nextScroll = Math.min(currentScroll + viewportHeight * 0.8, docHeight);

                window.scrollTo({ top: nextScroll, behavior: 'instant' });

                return {
                    current: nextScroll,
                    total: docHeight,
                    done: nextScroll >= docHeight - viewportHeight
                };
            })()
        """

        let scrollToTopScript = "window.scrollTo(0, 0)"

        // Scroll through the entire page incrementally
        for _ in 0..<20 { // Max 20 scroll steps
            let result = try? await webView.evaluateJavaScript(incrementalScrollScript)

            // Wait for content to load after each scroll
            try? await Task.sleep(nanoseconds: UInt64(config.scrollDelay * 1_000_000_000))

            // Check if we've reached the bottom
            if let dict = result as? [String: Any],
               let done = dict["done"] as? Bool,
               done {
                break
            }
        }

        // Additional wait at the bottom for any final lazy content
        try? await Task.sleep(nanoseconds: 500_000_000)

        // Scroll back to top
        _ = try? await webView.evaluateJavaScript(scrollToTopScript)

        // Wait for content to stabilize
        await waitForContentStability(webView: webView)
    }

    /// Wait until the page content stops changing (indicates lazy loading is complete)
    private func waitForContentStability(webView: WKWebView, maxWait: TimeInterval = 3.0) async {
        let getContentLength = """
            document.body.innerHTML.length
        """

        var lastLength = 0
        var stableCount = 0
        let checkInterval: UInt64 = 300_000_000 // 300ms
        let maxChecks = Int(maxWait / 0.3)

        for _ in 0..<maxChecks {
            if let length = try? await webView.evaluateJavaScript(getContentLength) as? Int {
                if length == lastLength {
                    stableCount += 1
                    // Content hasn't changed for 2 checks (~600ms), consider it stable
                    if stableCount >= 2 {
                        break
                    }
                } else {
                    stableCount = 0
                    lastLength = length
                }
            }

            try? await Task.sleep(nanoseconds: checkInterval)
        }
    }
}

// MARK: - WKNavigationDelegate

extension AuthenticatedFetcher: WKNavigationDelegate {

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.timeoutTask?.cancel()
            self.extractHTML()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.handleNavigationError(error)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.handleNavigationError(error)
        }
    }

    private func handleNavigationError(_ error: Error) {
        guard let continuation = self.continuation else { return }
        self.continuation = nil

        timeoutTask?.cancel()

        let result = FetchResult(
            html: "",
            finalURL: webView?.url ?? URL(string: "about:blank")!,
            success: false,
            error: "Navigation failed: \(error.localizedDescription)"
        )

        cleanup()
        continuation.resume(returning: result)
    }

    nonisolated func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // Allow all navigation - we want to follow redirects
        decisionHandler(.allow)
    }

    nonisolated func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        Task { @MainActor in
            // Check for HTTP errors
            if let httpResponse = navigationResponse.response as? HTTPURLResponse {
                if httpResponse.statusCode >= 400 {
                    guard let continuation = self.continuation else {
                        decisionHandler(.cancel)
                        return
                    }
                    self.continuation = nil
                    self.timeoutTask?.cancel()

                    let result = FetchResult(
                        html: "",
                        finalURL: webView.url ?? URL(string: "about:blank")!,
                        success: false,
                        error: "HTTP error: \(httpResponse.statusCode)"
                    )

                    self.cleanup()
                    continuation.resume(returning: result)
                    decisionHandler(.cancel)
                    return
                }
            }

            decisionHandler(.allow)
        }
    }
}
