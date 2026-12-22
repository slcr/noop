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

    /// A strap first worn on the Saturday: one day is no week, four are.
    func testAWeekNeedsFourDays() {
        for count in 1...7 {
            let first = BodyAgeWeekly.shift(lastSat, by: 1 - count)!
            let rows = BodyAgeWeekly.rows(satKey: lastSat, days: days(from: first, count: count) { self.daily($0) },
                                          age: 40, today: today)
            XCTAssertEqual(rows.isEmpty, count < 4, "\(count) days")
        }
    }

    /// Each measurement is held to the floor on its own: one night of HRV leaves HRV out, not the week.
    func testAMeasurementWithTooFewDaysIsLeftOut() {
        let data = days(from: "2026-12-13", count: 7) { self.daily($0, avgHrv: $0 == self.lastSat ? 20 : nil) }
        let keys = Set(BodyAgeWeekly.rows(satKey: lastSat, days: data, age: 40, today: today).map(\.key))
        XCTAssertTrue(keys.contains("body_age_f_rhr"))
        XCTAssertFalse(keys.contains("body_age_f_hrv"))
    }

    /// Only a week with too few days loses its stored value. One without any keeps it.
    func testThinWeeksAreTheOnesWithSomeDays() {
        let data = days(from: lastSat, count: 1) { self.daily($0) } + days(from: "2026-11-29", count: 7) { self.daily($0) }
        let sats = [lastSat, "2026-12-12", "2026-12-05"]
        let points = sats.flatMap { BodyAgeWeekly.rows(satKey: $0, days: data, age: 40, today: today) }
        XCTAssertEqual(BodyAgeWeekly.thinWeeks(sats, days: data, scored: points), [lastSat])
        XCTAssertEqual(Set(BodyAgeWeekly.allKeys).count, 20)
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

    /// Answers move no trend: they step once and then stay.
    func testPaceIgnoresAnsweredFactors() {
        let strap = ["rhr": -1.0, "hrv": -0.5, "sleep": 0.2]
        let history = BodyAgeHistory(weeks: [
            week("2026-12-05", years: strap),
            week("2026-12-12", years: strap.merging(["strength": -1.4, "vo2max": -0.6]) { a, _ in a }),
        ])
        XCTAssertEqual(history.paceWeeks.map(\.offset), [-1.3, -1.3])
    }

    // MARK: Answers

    /// The change from last week is the body's, not the new factor's.
    func testPreviousAgeIsHeldToTheSameFactors() {
        let strap = ["rhr": -1.0, "hrv": -0.5, "sleep": 0.2]
        let history = BodyAgeHistory(weeks: [
            week("2026-12-05", bodyAge: 38.7, years: strap),
            week("2026-12-12", bodyAge: 37.1, years: strap.merging(["strength": -1.4]) { a, _ in a }.merging(["rhr": -1.2]) { $1 }),
        ])
        XCTAssertEqual(history.latest!.bodyAge - history.previousAge!, -0.2, accuracy: 1e-9)
    }

    func testAWeekWithAnswersAddsUp() {
        let data = days(from: "2026-12-13", count: 7) { self.daily($0) }
        let answers = LifestyleAnswers(strengthMinutes: 45, drinksPerWeek: 18, smoking: .quit)
        let rows = BodyAgeWeekly.rows(satKey: lastSat, days: data, age: 40, today: today,
                                      extras: .init(answers: answers, fitness: (48, "male")))
        let byKey = Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0.value) })
        let sum = BodyAgeWeekly.factorKeys.compactMap { byKey[BodyAgeWeekly.yearsKey($0)] }
        XCTAssertEqual(sum.count, 9)
        XCTAssertEqual(byKey["body_age"]!, 40 + sum.reduce(0, +), accuracy: 1e-9)
        XCTAssertEqual(byKey["body_age_in_alcohol"], 18)
    }

    /// Answering for a stored week gives what scoring it with the answers would have, and taking the
    /// answers back restores it.
    func testAdjustingAStoredWeekMatchesScoringIt() {
        let data = days(from: "2026-12-13", count: 7) { self.daily($0) }
        func scoredWeek(_ answers: LifestyleAnswers) -> BodyAgeHistory.Week {
            let rows = BodyAgeWeekly.rows(satKey: lastSat, days: data, age: 40, today: today, extras: .init(answers: answers))
            return applied(rows, to: BodyAgeHistory.Week(day: lastSat, date: BodyAgeSnapshot.date(lastSat)!, bodyAge: 0, years: [:], inputs: [:]), drop: [])
        }
        let bare = scoredWeek(.init())
        for answers in [LifestyleAnswers(strengthMinutes: 20), .init(drinksPerWeek: 28, smoking: .light),
                        .init(strengthMinutes: 90, drinksPerWeek: 0, smoking: .never)] {
            let change = BodyAgeWeekly.adjusted(bare, answers: answers)
            let answered = applied(change.rows, to: bare, drop: change.drop), direct = scoredWeek(answers)
            XCTAssertEqual(answered.bodyAge, direct.bodyAge, accuracy: 1e-9)
            XCTAssertEqual(answered.vitality!, direct.vitality!, accuracy: 1e-9)
            XCTAssertEqual(answered.years, direct.years)
            let back = BodyAgeWeekly.adjusted(answered, answers: .init())
            XCTAssertEqual(applied(back.rows, to: answered, drop: back.drop).bodyAge, bare.bodyAge, accuracy: 1e-9)
            XCTAssertTrue(BodyAgeWeekly.adjusted(answered, answers: answers).rows.isEmpty)
        }
    }

    private func applied(_ rows: [MetricPoint], to week: BodyAgeHistory.Week, drop: [String]) -> BodyAgeHistory.Week {
        let byKey = Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0.value) })
        var years = week.years, inputs = week.inputs
        for key in BodyAgeWeekly.factorKeys {
            if drop.contains(BodyAgeWeekly.yearsKey(key)) { years[key] = nil; inputs[key] = nil }
            if let v = byKey[BodyAgeWeekly.yearsKey(key)] { years[key] = v }
            if let v = byKey[BodyAgeWeekly.inputKey(key)] { inputs[key] = v }
        }
        return BodyAgeHistory.Week(day: week.day, date: week.date, bodyAge: byKey["body_age"] ?? week.bodyAge,
                                   years: years, inputs: inputs, vitality: byKey["vitality"] ?? week.vitality)
    }

    func testAFirstAnswerHoldsForAllWeeksAndAChangeFromThenOn() {
        var log = LifestyleAnswers.Log()
        log.set(.init(drinksPerWeek: 18), from: "2026-11-07")
        XCTAssertEqual(log.on("2026-01-03").drinksPerWeek, 18)
        log.set(.init(strengthMinutes: 45, drinksPerWeek: 4), from: "2026-12-05")
        XCTAssertEqual(log.on("2026-11-28"), .init(strengthMinutes: 45, drinksPerWeek: 18))
        XCTAssertEqual(log.on("2026-12-05"), .init(strengthMinutes: 45, drinksPerWeek: 4))
        log.set(.init(strengthMinutes: 45), from: "2026-12-12")
        XCTAssertNil(log.on("2026-11-28").drinksPerWeek)
        XCTAssertNil(log.latest.drinksPerWeek)
    }

    // MARK: Plan weeks

    func testPlanWeeksRunSundayToSaturday() {
        let plan = BodyAgePlan.Plan(years: 1, weeks: 3, steps: [])
        // Monday 21 December: this week still has room.
        let monday = ActiveBodyAgePlan.start(plan, target: 37, today: "2026-12-21")
        XCTAssertEqual(monday.firstSaturday, "2026-12-26")
        XCTAssertEqual(["2026-12-21", "2026-12-26", "2026-12-27", "2027-01-09", "2027-01-10"].map { monday.week(on: $0) }, [1, 1, 2, 3, 4])
        XCTAssertFalse(monday.isOver(on: "2027-01-09")); XCTAssertTrue(monday.isOver(on: "2027-01-10"))
        // Friday: starts with the next week, and reads week 1 until then.
        let friday = ActiveBodyAgePlan.start(plan, target: 37, today: "2026-12-25")
        XCTAssertEqual(friday.firstSaturday, "2027-01-02")
        XCTAssertEqual(friday.week(on: "2026-12-25"), 1)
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
        for key in BodyAgeWeekly.strapKeys + ["strength", "alcohol"] {
            let spec = BodyAgeWhatIf.range(key)
            XCTAssertNotNil(spec, key)
            XCTAssertGreaterThan(spec!.step, 0)
        }
        XCTAssertTrue(BodyAgeWhatIf.range("rhr")!.range.contains(65))
        XCTAssertTrue(BodyAgeWhatIf.range("sleep")!.range.contains(7.5))
        XCTAssertTrue(BodyAgeWhatIf.range("steps")!.range.contains(7000))
    }
}
