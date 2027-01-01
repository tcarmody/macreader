import XCTest
@testable import ReaderKit

final class ArticleOutlineTests: XCTestCase {
    func testMarksHeadingsAndListsThemInOrder() {
        let outline = ArticleOutline(html: """
        <p>Intro.</p>
        <h2 class="a">What happened</h2><p>One.</p>
        <h3>The <em>small</em> print &amp; more</h3><p>Two.</p>
        <h2>Why it matters</h2><p>Three.</p>
        """)
        XCTAssertEqual(outline.items.map(\.text), ["What happened", "The small print & more", "Why it matters"])
        XCTAssertEqual(outline.items.map(\.depth), [1, 2, 1])
        XCTAssertTrue(outline.isWorthShowing)
        XCTAssertTrue(outline.html.contains(#"<h2 class="a" data-outline="0">What happened</h2>"#))
        XCTAssertTrue(outline.html.contains(#"<h3 data-outline="1">The <em>small</em> print &amp; more</h3>"#))
        XCTAssertTrue(outline.html.contains(#"<h2 data-outline="2">Why it matters</h2>"#))
        XCTAssertTrue(outline.html.contains("<p>Three.</p>"))
    }

    func testAnArticleWrittenInOneLevelIsFlat() {
        let outline = ArticleOutline(html: "<h3>One</h3><h3>Two</h3><h3>Three</h3>")
        XCTAssertEqual(outline.items.map(\.depth), [1, 1, 1])
    }

    func testTwoHeadingsAreNotAnOutline() {
        let outline = ArticleOutline(html: "<h2>One</h2><p>Text.</p><h2>Two</h2>")
        XCTAssertEqual(outline.items.count, 2)
        XCTAssertFalse(outline.isWorthShowing)
    }

    func testEmptyHeadingsAreLeftOutAndUnmarked() {
        let outline = ArticleOutline(html: "<h2> <img src=\"a.png\"> </h2><h2>Real</h2>")
        XCTAssertEqual(outline.items.map(\.text), ["Real"])
        XCTAssertTrue(outline.html.contains(#"<h2 data-outline="0">Real</h2>"#))
        XCTAssertTrue(outline.html.contains("<h2> <img src=\"a.png\"> </h2>"))
    }

    func testTextWithoutHeadingsIsUnchanged() {
        let html = "<p>Just a paragraph, with <b>bold</b>.</p>"
        let outline = ArticleOutline(html: html)
        XCTAssertEqual(outline.html, html)
        XCTAssertTrue(outline.items.isEmpty)
    }

    func testActiveSectionIsTheLastHeadingAboveTheReadingLine() {
        let tops: [CGFloat] = [200, 900, 1600]
        XCTAssertNil(ArticleOutline.activeIndex(headingTops: tops, viewTop: 0))
        XCTAssertEqual(ArticleOutline.activeIndex(headingTops: tops, viewTop: 104), 0)
        XCTAssertEqual(ArticleOutline.activeIndex(headingTops: tops, viewTop: 1000), 1)
        XCTAssertEqual(ArticleOutline.activeIndex(headingTops: tops, viewTop: 5000), 2)
        XCTAssertNil(ArticleOutline.activeIndex(headingTops: [], viewTop: 5000))
    }
}
