import XCTest
import DPUI
@testable import ReaderKit

@MainActor
final class TypeThemeSettingsTests: XCTestCase {
    func testDefaultsAreFrontPageWithTheThemesTextFace() {
        let settings = AppSettings.default
        XCTAssertEqual(settings.typeTheme, .frontPage)
        XCTAssertEqual(settings.contentTypeface, .theme)
        XCTAssertTrue(settings.articleTextCSSFontFamily.contains("Newsreader"))
    }

    func testAChosenContentTypefaceReplacesTheThemesTextFace() {
        var settings = AppSettings.default
        settings.typeTheme = .metro
        XCTAssertTrue(settings.articleTextCSSFontFamily.contains("Avenir"))
        XCTAssertEqual(settings.articleTextScale, TypeTheme.metro.textScale)
        settings.contentTypeface = .georgia
        XCTAssertEqual(settings.articleTextCSSFontFamily, ContentTypeface.georgia.cssFontFamily)
        XCTAssertEqual(settings.articleTextScale, 1)
    }

    /// "system" was the default before type themes, so it moves to the
    /// theme's face once; a face someone picked stays.
    func testStoredContentTypefaceCarriesOver() {
        XCTAssertEqual(AppSettings.contentTypeface(stored: nil, hasTypeTheme: false), .theme)
        XCTAssertEqual(AppSettings.contentTypeface(stored: "system", hasTypeTheme: false), .theme)
        XCTAssertEqual(AppSettings.contentTypeface(stored: "system", hasTypeTheme: true), .system)
        XCTAssertEqual(AppSettings.contentTypeface(stored: "charter", hasTypeTheme: false), .charter)
        XCTAssertEqual(AppSettings.contentTypeface(stored: "gone", hasTypeTheme: true), .theme)
    }

    func testReaderStylesCarryTheHeadlineFace() {
        let css = ReaderHTML.styles(
            fontFamily: TypeTheme.frontPage.textCSSFontFamily, headlineTheme: .frontPage,
            fontSize: 16, lineHeight: 1.5, theme: .auto,
            accessibilityContrast: false, reduceTransparency: false)
        XCTAssertTrue(css.contains("font-family: 'Libre Franklin'"))
        XCTAssertTrue(css.contains("font-family: 'Newsreader'"))
        XCTAssertTrue(css.contains("font-weight: 800"))
    }
}
