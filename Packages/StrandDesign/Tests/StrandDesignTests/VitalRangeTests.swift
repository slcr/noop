import XCTest
@testable import StrandDesign

final class VitalRangeTests: XCTestCase {
    private func item(_ value: Double, _ range: ClosedRange<Double>? = 40...60) -> VitalRangeItem {
        VitalRangeItem(id: "\(value)", title: "HRV", symbol: "heart", number: "\(value)", unit: "ms",
                       value: value, range: range)
    }

    func testCountsLeaveOutReadingsWithoutARange() {
        let counts = VitalRangeSummary.counts([item(50), item(40), item(61), item(39), item(5, nil)])
        XCTAssertEqual(counts.inside, 2)
        XCTAssertEqual(counts.outside, 2)
        XCTAssertNil(VitalRangeSummary.headline([item(5, nil)]))
        XCTAssertNil(VitalRangeSummary.headline([]))
    }

    func testHeadlineNamesOnlyWhatIsThere() {
        XCTAssertEqual(VitalRangeSummary.headline([item(50)]),
                       String(localized: "All in range", bundle: .module))
        XCTAssertEqual(VitalRangeSummary.headline([item(70)]),
                       String(localized: "\(1) outside range", bundle: .module))
        XCTAssertEqual(VitalRangeSummary.headline([item(50), item(51), item(70)]),
                       String(localized: "\(2) in range, \(1) outside", bundle: .module))
    }

    /// "All" is only said when every reading has a verdict.
    func testHeadlineDoesNotSpeakForUnjudgedReadings() {
        XCTAssertEqual(VitalRangeSummary.headline([item(50), item(51), item(5, nil)]),
                       String(localized: "\(2) in range", bundle: .module))
        XCTAssertEqual(VitalRangeSummary.headline([item(50), item(70), item(5, nil)]),
                       String(localized: "\(1) in range, \(1) outside", bundle: .module))
    }
}
