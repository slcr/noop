import XCTest
@testable import StrandAnalytics

final class BodyAgeOutlookTests: XCTestCase {

    /// `count` weekly offsets starting at `start` years and drifting `perYear` years a year, with a
    /// repeatable scatter of `noise` years.
    private func weeks(_ count: Int, start: Double = -1, perYear: Double = 0, noise: Double = 0) -> [BodyAgeOutlook.WeekOffset] {
        var seed: UInt64 = 42
        func unit() -> Double {   // deterministic, roughly uniform in −1…1
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 30) - 1
        }
        return (0..<count).map { i in
            BodyAgeOutlook.WeekOffset(day: 20_000 + i * 7,
                                      offset: start + perYear * Double(i * 7) / 365.25 + noise * unit())
        }
    }

    // MARK: Pace

    func testNoWeeksGivesNoPace() {
        XCTAssertNil(BodyAgeOutlook.pace([]))
    }

    /// A flat offset is real time, whatever the offset itself is.
    func testFlatOffsetIsRealTime() {
        for start in [-6.0, 0, 4] {
            let p = BodyAgeOutlook.pace(weeks(52, start: start))!
            XCTAssertEqual(p.pace, 1, accuracy: 0.001)
            XCTAssertTrue(p.established)
            XCTAssertEqual(p.weeksNeeded, 0)
        }
    }

    /// The pace follows the true drift across a range of them once a year of weeks is in.
    func testPaceTracksTheDriftOverAYear() {
        for drift in [-1.5, -0.5, 0.3, 1.2] {
            let p = BodyAgeOutlook.pace(weeks(52, perYear: drift))!
            XCTAssertTrue(p.established, "drift \(drift)")
            // Shrunk slightly toward real time, never past it and never the wrong way.
            XCTAssertEqual(p.pace, 1 + drift, accuracy: 0.08, "drift \(drift)")
            XCTAssertLessThanOrEqual(abs(p.pace - 1), abs(drift) + 1e-9, "drift \(drift)")
            XCTAssertLessThanOrEqual(p.low, p.pace)
            XCTAssertGreaterThanOrEqual(p.high, p.pace)
        }
    }

    /// Eight weeks of a clear trend are not enough to call it: the estimate stays much nearer real time
    /// than the raw slope (which would read −1×), is not established, and says how many more weeks it needs.
    func testFewWeeksStayNearRealTimeAndUnestablished() {
        let p = BodyAgeOutlook.pace(weeks(8, perYear: -2))!
        XCTAssertFalse(p.established)
        XCTAssertGreaterThan(p.pace, 0.5)
        XCTAssertLessThan(p.pace, 1)
        XCTAssertGreaterThan(p.weeksNeeded ?? 0, 0)
        XCTAssertGreaterThan(p.high - p.low, 1)
    }

    /// Scatter with no trend reads as real time, and more scatter needs more weeks.
    func testNoiseAloneIsNotATrend() {
        let quiet = BodyAgeOutlook.pace(weeks(52, noise: 0.3))!
        XCTAssertEqual(quiet.pace, 1, accuracy: 0.3)
        let calm = BodyAgeOutlook.pace(weeks(10, noise: 0.2))!
        let rough = BodyAgeOutlook.pace(weeks(10, noise: 0.9))!
        XCTAssertFalse(calm.established)
        XCTAssertFalse(rough.established)
        XCTAssertGreaterThan(rough.weeksNeeded!, calm.weeksNeeded!)
    }

    /// The weeks-needed count is honest: adding that many weeks at the same scatter establishes it.
    func testWeeksNeededIsEnough() {
        let p = BodyAgeOutlook.pace(weeks(10))!
        XCTAssertFalse(p.established)
        XCTAssertTrue(BodyAgeOutlook.pace(weeks(10 + p.weeksNeeded!))!.established)
        XCTAssertFalse(BodyAgeOutlook.pace(weeks(10 + p.weeksNeeded! - 1))!.established)
    }

    /// Weeks that vary too much for even a full year of them never promise a number of weeks to wait.
    func testHopelessScatterPromisesNoWeeks() {
        for count in [10, 52] {
            let p = BodyAgeOutlook.pace(weeks(count, noise: 4))!
            XCTAssertFalse(p.established, "\(count) weeks")
            XCTAssertNil(p.weeksNeeded, "\(count) weeks")
        }
    }

    /// The same values in spells of several weeks are weaker evidence than shuffled ones, so their range
    /// is wider. The spells go up and down alike: neither order has a trend.
    func testSpellsWidenTheRange() {
        func pace(_ sign: (Int) -> Double) -> BodyAgeOutlook.Pace {
            BodyAgeOutlook.pace((0..<48).map { .init(day: 20_000 + $0 * 7, offset: sign($0) * 0.6) })!
        }
        let alternating = pace { $0 % 2 == 0 ? 1 : -1 }
        for length in [3, 4, 6] {
            let spells = pace { ($0 / length) % 2 == 0 ? 1 : -1 }
            XCTAssertGreaterThan(spells.high - spells.low, 1.2 * (alternating.high - alternating.low), "spells of \(length)")
        }
    }

    /// Weeks older than a year do not count, and order does not matter.
    func testWindowAndOrder() {
        let old = weeks(60, perYear: 5).prefix(8).map { BodyAgeOutlook.WeekOffset(day: $0.day - 3000, offset: $0.offset) }
        let recent = weeks(52)
        let p = BodyAgeOutlook.pace(Array(old) + recent.reversed())!
        XCTAssertEqual(p.weeks, 52)
        XCTAssertEqual(p.pace, 1, accuracy: 0.001)
    }

    /// A runaway trend is held inside the display range.
    func testPaceIsClamped() {
        let fast = BodyAgeOutlook.pace(weeks(52, perYear: 9))!
        XCTAssertEqual(fast.pace, BodyAgeOutlook.displayRange.upperBound)
        let slow = BodyAgeOutlook.pace(weeks(52, perYear: -9))!
        XCTAssertEqual(slow.pace, BodyAgeOutlook.displayRange.lowerBound)
    }

    // MARK: Outlook

    /// The offset holds for every year, whatever it is.
    func testOutlookHoldsTheOffset() {
        for offset in [-3.1, 0, 4.5] {
            let pts = BodyAgeOutlook.outlook(chronoAge: 34, offset: offset)
            XCTAssertEqual(pts.count, 21)
            XCTAssertEqual(pts[0].bodyAge, 34 + offset, accuracy: 1e-9)
            XCTAssertEqual(pts[20].age, 54, accuracy: 1e-9)
            XCTAssertEqual(pts[20].bodyAge, 54 + offset, accuracy: 1e-9)
        }
    }

    /// A changed offset moves every year by the same amount: what a what-if is worth now, it is worth later.
    func testOutlookMovesWithTheOffset() {
        let before = BodyAgeOutlook.outlook(chronoAge: 34, offset: -1)
        let after = BodyAgeOutlook.outlook(chronoAge: 34, offset: -2.7)
        for (a, b) in zip(before, after) { XCTAssertEqual(a.bodyAge - b.bodyAge, 1.7, accuracy: 1e-9) }
    }

    /// Body age stays inside the engine's own clamp.
    func testOutlookRespectsTheBodyAgeClamp() {
        let old = BodyAgeOutlook.outlook(chronoAge: 80, offset: 8)
        XCTAssertEqual(old[20].bodyAge, VitalityEngine.maxBodyAge)
        let young = BodyAgeOutlook.outlook(chronoAge: 21, offset: -4, horizon: 2)
        XCTAssertEqual(young[0].bodyAge, VitalityEngine.minBodyAge)
        XCTAssertEqual(young.count, 3)
    }

    // MARK: Engine helpers

    /// The offset is the sum of the factor years, and can be limited to some factors.
    func testOffsetYearsMatchesContributions() {
        let inputs = VitalityEngine.Inputs(chronoAge: 40, restingHR: 55, sleepHours: 6, sleepConsistency: 0.9,
                                           rmssd: 50, rmssdNorm: 33, steps: 9000)
        let all = VitalityEngine.contributions(inputs).reduce(0) { $0 + $1.years }
        XCTAssertEqual(VitalityEngine.offsetYears(inputs), all, accuracy: 1e-12)
        let rhr = VitalityEngine.contributions(inputs).first { $0.key == "rhr" }!.years
        XCTAssertEqual(VitalityEngine.offsetYears(inputs, factors: ["rhr"]), rhr, accuracy: 1e-12)
    }

    /// One input changed prices exactly that factor's change.
    func testChangingOneInputMovesOnlyItsFactor() {
        var inputs = VitalityEngine.Inputs(chronoAge: 40, restingHR: 70, sleepHours: 6, sleepConsistency: 0.7,
                                           rmssd: 30, rmssdNorm: 33, steps: 4000)
        let before = VitalityEngine.offsetYears(inputs)
        inputs.steps = 7000
        let after = VitalityEngine.offsetYears(inputs)
        XCTAssertEqual(after - before, VitalityEngine.years(forLnHazard: -3 * 0.064), accuracy: 1e-9)
    }
}
