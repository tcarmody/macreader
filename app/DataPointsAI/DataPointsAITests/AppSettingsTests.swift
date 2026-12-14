import XCTest
import Foundation
import DPUI
@testable import DataPointsAI

@MainActor
final class AppSettingsTests: XCTestCase {
    /// The settings API returns only the server's fields. Decoding fills the
    /// Mac-only ones with defaults, and the app used to assign that whole,
    /// which reset font sizes and themes on every refresh.
    func testServerSettingsKeepTheMacOnlyOnes() throws {
        var local = AppSettings.default
        local.articleFontSize = .extraLarge
        local.readerModeFontSize = .small
        local.articleTheme = .noir
        local.listDensity = .compact
        local.hideDuplicates = true

        let json = #"{"refresh_interval_minutes": 15, "auto_summarize": true, "mark_read_on_open": false, "default_model": "sonnet", "llm_provider": "anthropic"}"#
        let server = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(server.articleFontSize, .medium, "precondition: the response carries defaults")

        let merged = local.adoptingServerFields(from: server)
        XCTAssertEqual(merged.articleFontSize, .extraLarge)
        XCTAssertEqual(merged.readerModeFontSize, .small)
        XCTAssertEqual(merged.articleTheme, .noir)
        XCTAssertEqual(merged.listDensity, .compact)
        XCTAssertTrue(merged.hideDuplicates)
        XCTAssertEqual(merged.refreshIntervalMinutes, 15)
        XCTAssertTrue(merged.autoSummarize)
        XCTAssertFalse(merged.markReadOnOpen)
        XCTAssertEqual(merged.defaultModel, "sonnet")
    }
}
