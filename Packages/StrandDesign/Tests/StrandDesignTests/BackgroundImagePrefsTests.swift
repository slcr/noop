import XCTest
@testable import StrandDesign

/// Pins the custom-background pref contract (#custom-background): the three pref-key strings and the
/// four `BackgroundFillMode` rawValues are persisted, so a drift would lose the user's choice.
final class BackgroundImagePrefsTests: XCTestCase {

    func testKeyLiteralsArePinned() {
        XCTAssertEqual(BackgroundImagePrefs.enabledKey, "noop.backgroundImageEnabled")
        XCTAssertEqual(BackgroundImagePrefs.fillModeKey, "noop.backgroundFillMode")
        XCTAssertEqual(BackgroundImagePrefs.presentKey, "noop.backgroundImagePresent")
        XCTAssertEqual(BackgroundImagePrefs.recentsKey, "noop.backgroundRecents")
    }

    func testFillModeRawValuesArePinned() {
        XCTAssertEqual(BackgroundFillMode.fill.rawValue, "fill")
        XCTAssertEqual(BackgroundFillMode.fit.rawValue, "fit")
        XCTAssertEqual(BackgroundFillMode.stretch.rawValue, "stretch")
        XCTAssertEqual(BackgroundFillMode.tile.rawValue, "tile")
        // Exactly these four, in this order.
        XCTAssertEqual(BackgroundFillMode.allCases.map(\.rawValue), ["fill", "fit", "stretch", "tile"])
    }

    func testResolveIsTolerantAndDefaultsToFill() {
        XCTAssertEqual(BackgroundFillMode.resolve("tile"), .tile)
        XCTAssertEqual(BackgroundFillMode.resolve("nonsense"), .fill)
        XCTAssertEqual(BackgroundFillMode.resolve(""), .fill)
    }
}
