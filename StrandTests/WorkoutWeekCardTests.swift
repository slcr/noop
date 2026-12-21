import XCTest
@testable import Strand

final class WorkoutWeekCardTests: XCTestCase {
    func testLongestDayAlwaysFitsItsPips() {
        for longest in stride(from: 0.0, through: 900, by: 7) {
            let scale = PipScale(longestDay: longest)
            XCTAssertLessThanOrEqual(longest / scale.minutesPerPip, Double(PipScale.rows - 1))
            // Split any way between weights and cardio, the two halves still fit.
            for share in [0.1, 0.35, 0.5, 0.9] {
                XCTAssertLessThanOrEqual(scale.pips(longest * share) + scale.pips(longest * (1 - share)), PipScale.rows)
            }
        }
    }

    func testAnyTrainingLightsAPip() {
        let scale = PipScale(longestDay: 600)
        XCTAssertEqual(scale.pips(0), 0)
        XCTAssertEqual(scale.pips(1), 1)
        XCTAssertEqual(PipScale(longestDay: 60).minutesPerPip, 10)
    }
}
