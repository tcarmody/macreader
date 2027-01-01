import XCTest
@testable import ReaderKit

/// A story row's lead image, as the article lists send it.
@MainActor
final class FeaturedImageTests: XCTestCase {
    private func article(_ image: String?) throws -> Article {
        let field = image.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"id": 1, "feed_id": 2, "url": "https://example.com/a", "title": "T", "summary_short": null,
         "is_read": false, "is_bookmarked": false, "published_at": null,
         "created_at": "2026-12-30T12:00:00Z", "is_featured": true, "featured_image": \(field)}
        """
        return try JSONHelper.decode(Article.self, from: Data(json.utf8))
    }

    func testListArticleCarriesItsImage() throws {
        let pictured = try article("https://cdn.example.com/lead.jpg")
        XCTAssertEqual(pictured.featuredImageURL, URL(string: "https://cdn.example.com/lead.jpg"))
    }

    func testNoImageWhenTheServerSendsNone() throws {
        XCTAssertNil(try article(nil).featuredImageURL)
    }

    func testOlderServerWithoutTheFieldStillDecodes() throws {
        let json = """
        {"id": 1, "feed_id": 2, "url": "https://example.com/a", "title": "T", "summary_short": null,
         "is_read": false, "is_bookmarked": false, "published_at": null, "created_at": "2026-12-30T12:00:00Z"}
        """
        XCTAssertNil(try JSONHelper.decode(Article.self, from: Data(json.utf8)).featuredImageURL)
    }

    func testOnlySecureAddressesLoad() throws {
        XCTAssertNil(try article("http://cdn.example.com/lead.jpg").featuredImageURL)
        XCTAssertNil(try article("not a url").featuredImageURL)
    }
}
