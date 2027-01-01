import XCTest
import DPUI
@testable import ReaderKit

@MainActor
final class TypeThemeSettingsTests: XCTestCase {
    func testDefaultsAreFrontPage() {
        let settings = AppSettings.default
        XCTAssertEqual(settings.typeTheme, .frontPage)
        XCTAssertFalse(settings.customTypefaces)
        XCTAssertTrue(settings.articleTextCSSFontFamily.contains("Newsreader"))
        XCTAssertEqual(settings.headlineTheme, .frontPage)
    }

    /// A saved app or content typeface doesn't override a theme; it applies
    /// only under Advanced.
    func testSavedTypefacesApplyOnlyUnderAdvanced() {
        var settings = AppSettings.default
        settings.typeTheme = .metro
        settings.appTypeface = .avenir
        settings.contentTypeface = .georgia
        XCTAssertTrue(settings.articleTextCSSFontFamily.contains("Avenir"))
        XCTAssertEqual(settings.effectiveAppTypeface, .system)
        XCTAssertEqual(settings.articleTextScale, TypeTheme.metro.textScale)

        settings.customTypefaces = true
        XCTAssertEqual(settings.articleTextCSSFontFamily, ContentTypeface.georgia.cssFontFamily)
        XCTAssertEqual(settings.effectiveAppTypeface, .avenir)
        XCTAssertNil(settings.headlineTheme)
        XCTAssertEqual(settings.articleTextScale, 1)
    }

    func testReaderStylesCarryTheHeadlineFace() {
        let css = ReaderHTML.styles(
            fontFamily: TypeTheme.frontPage.textCSSFontFamily, headlineTheme: .frontPage,
            fontSize: 16, lineHeight: 1.5, theme: .auto,
            accessibilityContrast: false, reduceTransparency: false)
        XCTAssertTrue(css.contains("font-family: 'Libre Franklin'"))
        XCTAssertTrue(css.contains("font-family: 'Newsreader'"))
        XCTAssertTrue(css.contains("font-weight: 700"))
        XCTAssertFalse(css.contains("font-weight: 800"))
    }
}
