import XCTest
@testable import DataPointsAI

@MainActor
final class ReaderLayoutTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 25, width: 1500, height: 900)

    func testQuotingTakesTheLeftHalf() {
        XCTAssertEqual(ReaderLayout.quoting.readerFrame(in: visible), CGRect(x: 0, y: 25, width: 750, height: 900))
        XCTAssertEqual(ReaderLayout.quoting.draftWindowLink?.absoluteString, "composer://draft?tile=half")
    }

    func testWritingLeavesTwoThirdsToTheDraft() {
        XCTAssertEqual(ReaderLayout.writing.readerFrame(in: visible), CGRect(x: 0, y: 25, width: 500, height: 900))
        XCTAssertEqual(ReaderLayout.writing.draftWindowLink?.absoluteString, "composer://draft?tile=twoThirds")
    }

    func testReadingTilesNothing() {
        XCTAssertNil(ReaderLayout.reading.readerFrame(in: visible))
    }
}
