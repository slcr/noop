import XCTest
@testable import StrandDesign

final class DashboardMetricsTests: XCTestCase {
    func testRangeIncludesBothLimitsAndRequiresAComparison() {
        let range = 10.0...20.0
        XCTAssertEqual(DashboardRange(value: 9.9, range: range), .below)
        XCTAssertEqual(DashboardRange(value: 10, range: range), .within)
        XCTAssertEqual(DashboardRange(value: 20, range: range), .within)
        XCTAssertEqual(DashboardRange(value: 20.1, range: range), .above)
        XCTAssertNil(DashboardRange(value: nil, range: range))
        XCTAssertNil(DashboardRange(value: .nan, range: range))
        XCTAssertNil(DashboardRange(value: 12, range: nil))
    }

    func testRangeRailMapsLowerAndUpperEdgesAndClampsOutliers() {
        let values = [-100.0, -1, 0, 1, 100]
        XCTAssertEqual(values.map { DashboardRange.position($0, in: -1...1) }, [0, 0.25, 0.5, 0.75, 1])
        XCTAssertEqual(DashboardRange.position(42, in: 42...42), 0.5)
    }
}
