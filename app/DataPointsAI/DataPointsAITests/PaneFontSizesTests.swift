import XCTest
import DPUI
@testable import DataPointsAI

@MainActor
final class PaneFontSizesTests: XCTestCase {
    /// A throwaway defaults domain, so the tests never touch the app's own.
    private func scratchDefaults() -> UserDefaults {
        let name = "PaneFontSizesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testStepsMoveOneAtATimeAndStopAtTheEnds() {
        XCTAssertEqual(FontScaleSteps.larger(than: 1.0), 1.15)
        XCTAssertEqual(FontScaleSteps.smaller(than: 1.0), 0.85)
        XCTAssertNil(FontScaleSteps.larger(than: FontScaleSteps.largest))
        XCTAssertNil(FontScaleSteps.smaller(than: FontScaleSteps.smallest))
        XCTAssertEqual(FontScaleSteps.clamp(1.12), 1.15)
        XCTAssertEqual(FontScaleSteps.clamp(.nan), 1.0)
    }

    func testPanesScaleIndependentlyAndPersist() {
        let defaults = scratchDefaults()
        let sizes = PaneFontSizes(defaults: defaults)
        sizes.increase(.list)
        sizes.increase(.list)
        XCTAssertEqual(sizes.scale(for: .list), 1.3)
        XCTAssertEqual(sizes.scale(for: .sidebar), 1.0)
        XCTAssertEqual(PaneFontSizes(defaults: defaults).scale(for: .list), 1.3)
        sizes.reset(.list)
        XCTAssertNil(defaults.object(forKey: FontPane.list.defaultsKey))
    }

    func testReaderSizeIsTheSettingNotAScale() {
        // The reader's size is Settings' font size; its scale never moves.
        let sizes = PaneFontSizes(defaults: scratchDefaults())
        sizes.increase(.reader)
        XCTAssertEqual(sizes.scale(for: .reader), 1.0)
        XCTAssertFalse(FontPane.reader.isScaled)
    }
}
