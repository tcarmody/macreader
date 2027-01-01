import XCTest
@testable import ReaderKit

/// The decoder the iOS app uses for titles in place of the HTML importer,
/// which can't run inside a SwiftUI update there.
final class HTMLEntityDecodingTests: XCTestCase {
    func testLeavesPlainTextAlone() {
        XCTAssertEqual("No entities here".decodingHTMLEntities(), "No entities here")
    }

    func testDecodesNamedEntities() {
        XCTAssertEqual("AT&amp;T &lt;b&gt; &quot;x&quot; it&apos;s".decodingHTMLEntities(),
                       "AT&T <b> \"x\" it's")
        XCTAssertEqual("Gemini&nbsp;3 &mdash; what&rsquo;s new&hellip;".decodingHTMLEntities(),
                       "Gemini\u{00A0}3 — what’s new…")
    }

    func testDecodesNumericEntities() {
        XCTAssertEqual("It&#8217;s &#x201C;here&#x201d; &#38; there".decodingHTMLEntities(),
                       "It’s “here” & there")
    }

    func testLeavesBareAmpersandsAndUnknownNames() {
        XCTAssertEqual("Q&A, R&D; AT&T".decodingHTMLEntities(), "Q&A, R&D; AT&T")
        XCTAssertEqual("&bogus; &#xZZ; &#1114112; &".decodingHTMLEntities(),
                       "&bogus; &#xZZ; &#1114112; &")
    }

    func testDecodesOnce() {
        XCTAssertEqual("&amp;lt;".decodingHTMLEntities(), "&lt;")
    }
}
