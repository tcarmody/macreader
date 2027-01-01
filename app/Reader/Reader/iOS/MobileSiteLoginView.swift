#if os(iOS)
import SwiftUI
import UIKit
import WebKit
import Combine
import DPUI

/// A browser sheet for signing in to a news site. The sign-in stays in the
/// app's own cookie store, which Extract with App Session reads, so a
/// subscriber's articles can be fetched in full. Safari's sign-ins can't be
/// shared with an app, so this is done once per site, here.
struct MobileSiteLoginView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser: LoginBrowser
    /// Called when the person says they have finished signing in.
    let onDone: () -> Void

    init(initialURL: URL, onDone: @escaping () -> Void) {
        _browser = StateObject(wrappedValue: LoginBrowser(url: initialURL))
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            LoginWebView(webView: browser.webView)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(browser.host ?? "Log In")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                            onDone()
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button {
                            browser.webView.goBack()
                        } label: {
                            Label("Back", systemImage: "chevron.backward")
                        }
                        .disabled(!browser.canGoBack)
                        Button {
                            browser.webView.goForward()
                        } label: {
                            Label("Forward", systemImage: "chevron.forward")
                        }
                        .disabled(!browser.canGoForward)
                        Spacer()
                        if browser.isLoading {
                            ProgressView()
                                .accessibilityLabel("Loading page")
                        }
                        Button {
                            browser.webView.reload()
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                    }
                }
        }
    }
}

/// Owns the sheet's web view and reports its state to the toolbar.
@MainActor
final class LoginBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var isLoading = true
    @Published var canGoBack = false
    @Published var canGoForward = false
    /// The site on screen, so the person can see where they are typing a password.
    @Published var host: String?

    init(url: URL) {
        webView = AuthenticatedFetcher.createLoginWebView()
        host = url.host()
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
    }

    private func sync(loading: Bool) {
        isLoading = loading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if let current = webView.url?.host() { host = current }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        sync(loading: true)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        sync(loading: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        sync(loading: false)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        sync(loading: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        sync(loading: false)
    }

    /// Sign-in pages often open the next step in a new window; there is only
    /// this one, so the link loads here.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

private struct LoginWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}
#endif
