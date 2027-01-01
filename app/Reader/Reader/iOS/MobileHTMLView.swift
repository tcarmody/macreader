#if os(iOS)
import SwiftUI
import UIKit
import WebKit
import DPUI

/// The article's HTML in a web view that is as tall as its content, so the
/// reader's own scroll view scrolls the headline, summary and article as one
/// page. Uses the same stylesheet as the Mac reader (`ReaderHTML`).
struct MobileHTMLView: UIViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    var fontSize: CGFloat = 17
    var lineHeight: CGFloat = 1.5
    var fontFamily: String = "-apple-system, sans-serif"
    /// The type theme whose headline face headings inside the article take.
    /// Nil under Advanced typefaces.
    var headlineTheme: TypeTheme? = nil
    var theme: ArticleTheme = .auto
    var accessibilityContrast: Bool = false
    var reduceTransparency: Bool = false
    /// Called when the page has finished loading, so the reader can swap
    /// its progress indicator for the article.
    var onLoaded: () -> Void = {}
    /// Called with where each outlined heading is, in points from the top of
    /// the page, whenever the page's layout settles.
    var onHeadingTops: (([CGFloat]) -> Void)? = nil

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "heightHandler")
        configuration.userContentController.add(context.coordinator, name: "outlineHandler")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let page = document
        context.coordinator.parent = self
        guard context.coordinator.lastPage != page else { return }
        context.coordinator.lastPage = page
        webView.loadHTMLString(page, baseURL: nil)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "heightHandler")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "outlineHandler")
    }

    private var document: String {
        """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>
                \(ReaderHTML.styles(fontFamily: fontFamily, headlineTheme: headlineTheme, fontSize: fontSize, lineHeight: lineHeight, theme: theme, accessibilityContrast: accessibilityContrast, reduceTransparency: reduceTransparency))
                /* The reader's own surface shows through, so the article has no
                   tinted block or edge of its own. */
                html, body { background: transparent; }
                body { padding: 0; border-radius: 0; -webkit-text-size-adjust: 100%; }
            </style>
        </head>
        <body>
            \(html)
            <div id="reader-page-end" style="clear: both; height: 1px; margin: 0; padding: 0;"></div>
            <script>
                \(ArticleOutline.reportScript)
                // The page's height is where its content ends, measured at a
                // mark after the last element and rounded up. (The body's
                // scrollHeight rounds down and can leave the last line cut.)
                var pageEnd = document.getElementById('reader-page-end');
                function reportHeight() {
                    setTimeout(function() {
                        var end = pageEnd.getBoundingClientRect().bottom + window.scrollY;
                        var height = Math.ceil(Math.max(end, document.body.getBoundingClientRect().bottom + window.scrollY)) + 2;
                        window.webkit.messageHandlers.heightHandler.postMessage(height);
                        reportOutline();
                    }, 50);
                }
                window.onload = reportHeight;
                // Bundled typefaces arrive after the first layout and change
                // where lines break.
                if (document.fonts && document.fonts.ready) { document.fonts.ready.then(reportHeight); }
                document.querySelectorAll('img').forEach(function(img) { img.onload = reportHeight; });
                if (typeof ResizeObserver !== 'undefined') {
                    new ResizeObserver(reportHeight).observe(document.body);
                }
            </script>
        </body>
        </html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: MobileHTMLView
        var lastPage: String?
        private var lastHeadingTops: [CGFloat]?

        init(_ parent: MobileHTMLView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "outlineHandler", let values = message.body as? [NSNumber] {
                let tops = values.map { CGFloat(truncating: $0) }
                guard tops != lastHeadingTops else { return }
                lastHeadingTops = tops
                let report = parent.onHeadingTops
                DispatchQueue.main.async { report?(tops) }
                return
            }
            guard message.name == "heightHandler", let value = message.body as? NSNumber else { return }
            let newHeight = CGFloat(truncating: value)
            guard newHeight > 0, abs(newHeight - parent.height) > 1 else { return }
            DispatchQueue.main.async { [parent] in
                parent.height = newHeight
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onLoaded()
            // A page reloaded while the reader is far down it (the text size
            // changed, say) is not drawn there until something asks.
            webView.setNeedsLayout()
            webView.scrollView.setNeedsDisplay()
        }

        /// A tapped link opens in the browser; the page itself never navigates.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}
#endif
