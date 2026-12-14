import Foundation
import XCTest
@testable import DataPointsAI

@MainActor
final class QuoteToDraftTests: XCTestCase {
    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testLinkCarriesPassageAndSource() throws {
        let article = try XCTUnwrap(URL(string: "https://www.example.com/a?b=1&c=2"))
        let link = try XCTUnwrap(ComposerQuoteLink.url(
            text: "  First line.\nSecond & third?  ", articleURL: article,
            title: "A Title", composerItemID: "cmp-item-abc"))
        XCTAssertEqual(link.scheme, "composer")
        XCTAssertEqual(link.host(), "quote")
        XCTAssertEqual(query(link), [
            "text": "First line.\nSecond & third?",
            "url": "https://www.example.com/a?b=1&c=2",
            "title": "A Title",
            "item": "cmp-item-abc",
        ])
    }

    func testLinkWithoutSourceOrItem() throws {
        let link = try XCTUnwrap(ComposerQuoteLink.url(text: "x", articleURL: nil, title: "", composerItemID: nil))
        XCTAssertEqual(query(link), ["text": "x"])
    }

    func testNothingToQuote() {
        XCTAssertNil(ComposerQuoteLink.url(text: " \n ", articleURL: nil, title: "T", composerItemID: nil))
    }

    func testLongPassageIsCut() throws {
        let long = String(repeating: "a", count: ComposerQuoteLink.maxLength + 10)
        let link = try XCTUnwrap(ComposerQuoteLink.url(text: long, articleURL: nil, title: "", composerItemID: nil))
        XCTAssertEqual(query(link)["text"]?.count, ComposerQuoteLink.maxLength)
    }

    func testActivityGatesQuoteOnSelection() {
        XCTAssertFalse(ReaderActivity.idle.hasSelection)
        XCTAssertTrue(ReaderAction.all.contains { $0.id == ReaderAction.quoteToDraft.id })
        XCTAssertEqual(ComposerHandoff.quote.message, "Quoted to Draft")
    }
}
