import XCTest
@testable import ReaderKit

final class RepeatedTitleTests: XCTestCase {
    func testDropsTheArticlesOwnCopyOfTheHeadline() {
        let html = """
        <p><a href="/llm">Large Language Models</a></p>
        <h1 class="title">Train a 291M Science LLM From Scratch on a Laptop &amp; $30 of GPUs</h1>
        <p>Every run started with a written prediction.</p>
        """
        let out = ReaderHTML.removingRepeatedTitle(
            from: html, title: "Train a 291M Science LLM From Scratch on a Laptop & $30 of GPUs")
        XCTAssertFalse(out.contains("<h1"))
        XCTAssertTrue(out.contains("Large Language Models"))
        XCTAssertTrue(out.contains("Every run started"))
    }

    func testMatchesDespiteQuoteStyleMarkupAndASiteSuffix() {
        let html = "<h2><span>It’s the “year” of small models</span></h2><p>Body</p>"
        let out = ReaderHTML.removingRepeatedTitle(
            from: html, title: "It's the \"year\" of small models | Example News")
        XCTAssertEqual(out, "<p>Body</p>")
    }

    func testKeepsOtherHeadings() {
        let html = "<h2>Background</h2><p>Body</p><h2>Results</h2>"
        XCTAssertEqual(ReaderHTML.removingRepeatedTitle(from: html, title: "A study of results"), html)
    }

    func testRemovesOnlyTheFirstCopy() {
        let html = "<h1>Same Words Here</h1><p>Body</p><h2>Same Words Here</h2>"
        XCTAssertEqual(ReaderHTML.removingRepeatedTitle(from: html, title: "Same Words Here"),
                       "<p>Body</p><h2>Same Words Here</h2>")
    }
}
