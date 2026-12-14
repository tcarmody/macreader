import XCTest
import AppKit
import DPUI
@testable import DataPointsAI

@MainActor
final class ReadingFaceTests: XCTestCase {
    /// EB Garamond and Courier Prime come from DPUI; the reader's HTML gets
    /// them as @font-face rules because the web view can't see fonts the
    /// app registered.
    func testBundledFacesReachTheReader() {
        for face in [ContentTypeface.ebGaramond, .courierPrime] {
            let css = BundledFont.fontFaceCSS(for: face.cssFontFamily)
            XCTAssertTrue(css.contains("@font-face"), "\(face.label) has no @font-face")
            XCTAssertTrue(css.contains("font-family: '\(face.label)'"))
        }
        XCTAssertEqual(BundledFont.fontFaceCSS(for: ContentTypeface.avenir.cssFontFamily), "")
    }

    func testBundledFacesKeepTheirStoredNames() {
        XCTAssertEqual(ContentTypeface(rawValue: "eb_garamond"), .ebGaramond)
        XCTAssertEqual(AppTypeface(rawValue: "courier_prime"), .courierPrime)
        XCTAssertEqual(AppTypeface.ebGaramond.fontFamily, "EB Garamond")
    }

    func testBundledFacesRegister() {
        XCTAssertTrue(BundledFont.registerAll())
        XCTAssertNotNil(NSFontManager.shared.font(withFamily: "EB Garamond", traits: [], weight: 5, size: 14))
    }
}
