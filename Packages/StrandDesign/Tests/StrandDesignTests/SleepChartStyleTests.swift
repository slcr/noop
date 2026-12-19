import XCTest
@testable import StrandDesign

/// Pins the Sleep-chart-style contract (#sleep-chart-style): the three rawValues and the storage key are
/// persisted, so a device reads its own choice consistently.
final class SleepChartStyleTests: XCTestCase {

    func testRawValuesArePinned() {
        XCTAssertEqual(SleepChartStyle.classic.rawValue, "classic")
        XCTAssertEqual(SleepChartStyle.filled.rawValue, "filled")
        XCTAssertEqual(SleepChartStyle.ribbon.rawValue, "ribbon")
        // Exactly these three, in this order.
        XCTAssertEqual(SleepChartStyle.garminFilled.rawValue, "garminFilled")
        XCTAssertEqual(SleepChartStyle.allCases.map(\.rawValue), ["classic", "filled", "garminFilled", "ribbon"])
        // Style → ramp mapping: Fill/Classic keep NOOP, Garmin Fill → Garmin, Ribbon → Oura.
        XCTAssertEqual(SleepChartStyle.filled.stagePalette, .noop)
        XCTAssertEqual(SleepChartStyle.garminFilled.stagePalette, .garmin)
        XCTAssertEqual(SleepChartStyle.ribbon.stagePalette, .oura)
        XCTAssertTrue(SleepChartStyle.filled.isFilled && SleepChartStyle.garminFilled.isFilled)
        XCTAssertFalse(SleepChartStyle.ribbon.isFilled || SleepChartStyle.classic.isFilled)
    }

    func testStorageKeyIsPinned() {
        XCTAssertEqual(SleepChartStyle.storageKey, "sleep.chart.style")
    }

    func testResolveIsTolerantAndDefaultsToClassic() {
        XCTAssertEqual(SleepChartStyle.resolve("filled"), .filled)
        XCTAssertEqual(SleepChartStyle.resolve("ribbon"), .ribbon)
        XCTAssertEqual(SleepChartStyle.resolve("nonsense"), .classic)
        XCTAssertEqual(SleepChartStyle.resolve(""), .classic)
    }
}
