import XCTest
@testable import Strand

/// #1535 follow-up: the Apple step total must reach storage as the SAME integer.
///
/// Apple's per-day figures arrive as `Double` and a step total genuinely can be fractional — the
/// aggregator accumulates per source before the winning source's figure is taken, and nothing constrains
/// a source to whole counts. Truncating instead of rounding stored a total one lower for a fractional
/// day.
///
/// Pins the rule rather than the symptom.
final class AppleStepsRoundingTests: XCTestCase {

    /// A whole total is unchanged — the common case must not move.
    func testWholeTotalsAreUnchanged() {
        XCTAssertEqual(AppleHealthImport.stepsInt(10_432), 10_432)
        XCTAssertEqual(AppleHealthImport.stepsInt(0), 0)
    }

    /// The regression: truncation lost a step here, storing 10432 instead of 10433.
    func testAFractionalTotalRoundsRatherThanTruncating() {
        XCTAssertEqual(AppleHealthImport.stepsInt(10_432.6), 10_433)
        XCTAssertEqual(AppleHealthImport.stepsInt(10_432.4), 10_432)
    }

    /// The half case, where the two languages' rules could have disagreed. `.rounded()` is
    /// half-away-from-zero, which equals half-up for the non-negative values a step count can take.
    func testTheHalfCaseRounding() {
        XCTAssertEqual(AppleHealthImport.stepsInt(10_432.5), 10_433)
        XCTAssertEqual(AppleHealthImport.stepsInt(0.5), 1)
    }
}
