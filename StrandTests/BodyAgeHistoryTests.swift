import XCTest
import StrandAnalytics
import WhoopStore
@testable import Strand

/// The Body Age page's data: the one-off fill of past weeks, the offsets the pace is fitted on, and the
/// what-if pricing. All pure, so no store and no strap.
@MainActor
final class BodyAgeHistoryTests: XCTestCase {

    private func daily(_ day: String, restingHr: Int? = 58, avgHrv: Double? = 45,
                       totalSleepMin: Double? = 440, steps: Int? = 8000) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: nil, deepMin: nil,
                    remMin: nil, lightMin: nil, disturbances: nil, restingHr: restingHr,
                    avgHrv: avgHrv, recovery: nil, strain: nil, exerciseCount: nil,
                    spo2Pct: nil, skinTempDevC: nil, respRateBpm: nil, steps: steps)
    }

    /// Every day from `from` for `count` days.
    private func days(from: String, count: Int, _ make: (String) -> DailyMetric) -> [DailyMetric] {
        (0..<count).compactMap { BodyAgeWeekly.shift(from, by: $0) }.map(make)
    }

    private func week(_ day: String, bodyAge: Double = 38, years: [String: Double],
                      inputs: [String: Double] = [:]) -> BodyAgeHistory.Week {
        BodyAgeHistory.Week(day: day, date: BodyAgeSnapshot.date(day)!, bodyAge: bodyAge, years: years, inputs: inputs)
    }

    // MARK: History fill

    /// 2026-12-19 is a Saturday. Ten full weeks of data end on it.
    private let today = "2026-12-21"
    private let lastSat = "2026-12-19"

    func testFillWritesEveryScoredWeekThatIsNotStored() {
        let data = days(from: "2026-10-11", count: 70) { self.daily($0) }   // Sun 11 Oct → Sat 19 Dec
        let stored: Set<String> = [lastSat, "2026-12-12"]
        let rows = BodyAgeWeekly.historyRows(days: data, stored: stored, today: today) { _ in 40 }
        let filled = Set(rows.filter { $0.key == BodyAgeWeekly.bodyAgeKey }.map(\.day))
        XCTAssertEqual(filled.count, 8)
        XCTAssertTrue(filled.isDisjoint(with: stored))
        XCTAssertTrue(filled.contains("2026-10-17"))
        // Each filled week carries its factor breakdown, like a week the recompute pass writes.
        XCTAssertEqual(rows.filter { $0.day == "2026-10-17" && $0.key.hasPrefix("body_age_f_") }.count, 5)
        XCTAssertEqual(rows.filter { $0.day == "2026-10-17" && $0.key.hasPrefix("body_age_in_") }.count, 5)
    }

    func testFillLeavesSparseWeeksEmptyAndUsesTheAgeOfTheWeek() {
        // Only resting HR in the older weeks: one factor, below the engine's gate.
        let thin = days(from: "2026-10-11", count: 35) { self.daily($0, avgHrv: nil, totalSleepMin: nil, steps: nil) }
        let full = days(from: "2026-11-15", count: 35) { self.daily($0) }
        var asked: [String] = []
        let rows = BodyAgeWeekly.historyRows(days: thin + full, stored: [], today: today) { day in
            asked.append(day)
            return day < "2026-12-01" ? 39 : 40
        }
        let ages = Dictionary(uniqueKeysWithValues: rows.filter { $0.key == BodyAgeWeekly.bodyAgeKey }.map { ($0.day, $0.value) })
        XCTAssertEqual(Set(ages.keys), ["2026-11-21", "2026-11-28", "2026-12-05", "2026-12-12", "2026-12-19"])
        // Same inputs, one year apart in age: the older week reads about a year lower (the HRV norm moves a little).
        XCTAssertEqual(ages["2026-12-19"]! - ages["2026-11-28"]!, 1, accuracy: 0.15)
        XCTAssertEqual(asked.count, BodyAgeWeekly.historyWeeks)
    }

    // MARK: Pace weeks

    /// A week scored without one of the latest week's factors is left out, and the offset only sums the
    /// latest week's factors.
    func testPaceWeeksUseOneFactorSet() {
        let history = BodyAgeHistory(weeks: [
            week("2026-11-28", years: ["rhr": -1, "hrv": -0.5, "sleep": 0.2]),                      // no steps
            week("2026-12-05", years: ["rhr": -1, "hrv": -0.5, "sleep": 0.2, "steps": -0.4, "consistency": 0.3]),
            week("2026-12-12", years: ["rhr": -0.8, "hrv": -0.5, "sleep": 0.1, "steps": -0.4]),
        ])
        let offsets = history.paceWeeks
        XCTAssertEqual(offsets.count, 2)
        XCTAssertEqual(offsets[0].offset, -1.7, accuracy: 1e-9)   // consistency not counted
        XCTAssertEqual(offsets[1].offset, -1.6, accuracy: 1e-9)
        XCTAssertEqual(offsets[1].day - offsets[0].day, 7)
    }

    func testPaceWeeksNeedTheEngineMinimumOfFactors() {
        let history = BodyAgeHistory(weeks: [week("2026-12-12", years: ["rhr": -1, "hrv": -0.5])])
        XCTAssertTrue(history.paceWeeks.isEmpty)
    }

    func testPreviousIsTheWeekBeforeTheLatestOnly() {
        let gap = BodyAgeHistory(weeks: [week("2026-11-28", years: [:]), week("2026-12-12", years: [:])])
        XCTAssertNil(gap.previous)
        let run = BodyAgeHistory(weeks: [week("2026-12-05", years: [:]), week("2026-12-12", years: [:])])
        XCTAssertEqual(run.previous?.day, "2026-12-05")
    }

    /// The spread is measured from the latest week, over the recent weeks, and needs four of them.
    func testRecentSpreadIsRelativeToTheLatestWeek() {
        func weeks(_ rhr: [Double]) -> BodyAgeHistory {
            BodyAgeHistory(weeks: rhr.enumerated().map { i, y in
                week(BodyAgeWeekly.shift("2026-09-05", by: i * 7)!, years: ["rhr": y, "hrv": 0, "sleep": 0])
            })
        }
        XCTAssertNil(weeks([-1, -2, -1.5]).recentSpread())
        let spread = weeks([-3, -1, -2, -0.5, -1.5]).recentSpread()!
        XCTAssertEqual(spread.weeks, 5)
        XCTAssertEqual(spread.range.lowerBound, -1.5, accuracy: 1e-9)   // −3 against −1.5
        XCTAssertEqual(spread.range.upperBound, 1, accuracy: 1e-9)      // −0.5 against −1.5
        // Only the most recent weeks count.
        let recent = weeks([-9, -1, -2, -0.5, -1.5]).recentSpread(weeks: 4)!
        XCTAssertEqual(recent.weeks, 4)
        XCTAssertEqual(recent.range.lowerBound, -0.5, accuracy: 1e-9)
    }

    // MARK: What if

    private var scored: BodyAgeHistory.Week {
        let inputs: [String: Double] = ["rhr": 62, "hrv": 38, "sleep": 6.5, "consistency": 0.8, "steps": 5000]
        let engine = BodyAgeWhatIf.inputs(inputs, age: 40)
        let years = Dictionary(uniqueKeysWithValues: VitalityEngine.contributions(engine).map { ($0.key, $0.years) })
        return week("2026-12-12", bodyAge: 40 + years.values.reduce(0, +), years: years, inputs: inputs)
    }

    func testNoOverridesChangeNothing() {
        XCTAssertTrue(BodyAgeWhatIf.changes(scored, age: 40, overrides: [:]).isEmpty)
        XCTAssertEqual(BodyAgeWhatIf.bodyAge(scored, age: 40, overrides: ["steps": 5000]), scored.bodyAge)
    }

    /// The what-if equals a full recompute with the changed inputs, across several changes.
    func testWhatIfMatchesARecompute() {
        let base = scored
        for overrides in [["steps": 9000.0], ["rhr": 52.0], ["sleep": 7.5, "consistency": 0.95],
                          ["hrv": 60.0, "steps": 2000.0, "rhr": 75.0]] {
            var values = base.inputs
            for (k, v) in overrides { values[k] = v }
            let expected = VitalityEngine.compute(BodyAgeWhatIf.inputs(values, age: 40))!.bodyAge
            XCTAssertEqual(BodyAgeWhatIf.bodyAge(base, age: 40, overrides: overrides), expected, accuracy: 1e-9,
                           "\(overrides)")
        }
    }

    /// More steps and a lower resting HR take years off; less sleep adds them.
    func testWhatIfDirections() {
        let base = scored
        XCTAssertLessThan(BodyAgeWhatIf.changes(base, age: 40, overrides: ["steps": 8000])["steps"]!, 0)
        XCTAssertLessThan(BodyAgeWhatIf.changes(base, age: 40, overrides: ["rhr": 50])["rhr"]!, 0)
        XCTAssertGreaterThan(BodyAgeWhatIf.changes(base, age: 40, overrides: ["sleep": 5])["sleep"]!, 0)
    }

    /// Only a factor the week was scored on, with a stored input, can be changed.
    func testWhatIfIgnoresFactorsTheWeekLacks() {
        let partial = week("2026-12-12", years: ["rhr": -0.5, "hrv": 0.2, "sleep": 0.1],
                           inputs: ["rhr": 60, "hrv": 35])
        XCTAssertEqual(BodyAgeWhatIf.keys(partial), ["rhr", "hrv"])
        XCTAssertTrue(BodyAgeWhatIf.changes(partial, age: 40, overrides: ["steps": 12_000, "sleep": 8]).isEmpty)
    }

    func testEverySliderRangeCoversItsReference() {
        for key in BodyAgeWeekly.factorKeys {
            let spec = BodyAgeWhatIf.range(key)
            XCTAssertNotNil(spec, key)
            XCTAssertGreaterThan(spec!.step, 0)
        }
        XCTAssertTrue(BodyAgeWhatIf.range("rhr")!.range.contains(65))
        XCTAssertTrue(BodyAgeWhatIf.range("sleep")!.range.contains(7.5))
        XCTAssertTrue(BodyAgeWhatIf.range("steps")!.range.contains(7000))
    }
}
