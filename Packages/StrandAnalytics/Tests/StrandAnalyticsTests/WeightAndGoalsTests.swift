import XCTest
import WhoopStore
@testable import StrandAnalytics

final class WeightAndGoalsTests: XCTestCase {

    private func series(_ kg: [Double], from day: Int = 1) -> [WeightTrend.Point] {
        kg.enumerated().map { .init(day: String(format: "2026-03-%02d", day + $0.offset), kg: $0.element) }
    }

    func testDayNumbersCountRealDays() throws {
        let day = { try XCTUnwrap(WeightTrend.dayNumber($0)) }
        XCTAssertEqual(try day("2026-03-01") - day("2026-02-28"), 1)
        XCTAssertEqual(try day("2024-03-01") - day("2024-02-28"), 2)
        XCTAssertEqual(try day("2027-01-01") - day("2026-12-31"), 1)
        XCTAssertEqual(try day("2027-01-01") - day("2026-01-01"), 365)
        XCTAssertNil(WeightTrend.dayNumber("nope"))
    }

    func testSmoothingAveragesSevenDaysAndIgnoresGaps() {
        let smooth = WeightTrend.smoothed(series([80, 82, 81]))
        XCTAssertEqual(smooth.map(\.kg), [80, 81, 81])
        let gap = WeightTrend.smoothed([.init(day: "2026-03-01", kg: 80), .init(day: "2026-03-20", kg: 90)])
        XCTAssertEqual(gap.last?.kg, 90, "a reading 19 days old is not in the window")
    }

    func testWeeklyChangeFollowsTheTrueRate() throws {
        for perWeek in [-0.7, 0, 0.35] {
            let points = series((0..<28).map { 80 + perWeek / 7 * Double($0) + ($0 % 2 == 0 ? 0.5 : -0.5) })
            XCTAssertEqual(try XCTUnwrap(WeightTrend.weeklyChange(points)), perWeek, accuracy: 0.03)
        }
        XCTAssertNil(WeightTrend.weeklyChange(series([80, 79, 78, 77])), "four days say nothing")
    }

    func testWeightProgressWorksInBothDirections() {
        XCTAssertEqual(WeightTrend.progress(start: 90, current: 85, target: 80), 0.5)
        XCTAssertEqual(WeightTrend.progress(start: 60, current: 65, target: 70), 0.5)
        XCTAssertEqual(WeightTrend.progress(start: 90, current: 92, target: 80), 0)
        XCTAssertEqual(WeightTrend.progress(start: 90, current: 79, target: 80), 1)
    }

    private func workout(_ sport: String, at ts: Int, minutes: Double) -> WorkoutRow {
        WorkoutRow(startTs: ts, endTs: ts + Int(minutes * 60), sport: sport, source: "manual",
                   durationS: minutes * 60, energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil,
                   distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
    }

    func testWeekCountsOnlyItsOwnWorkouts() {
        let week = PersonalGoals.week([
            workout("Strength Training", at: 100, minutes: 20), workout("Cycling", at: 200, minutes: 60),
            workout("Running", at: 99, minutes: 30), workout("Running", at: 1000, minutes: 30),
        ], from: 100, to: 1000)
        XCTAssertEqual(week.workouts, 2)
        XCTAssertEqual(week.strength, 1)
        XCTAssertEqual(week.activeMinutes, 80)
    }

    func testProgressKeepsNoReadingApartFromZero() {
        let missing = PersonalGoals.Progress(kind: .steps, value: nil, target: 8000)
        XCTAssertNil(missing.value)
        XCTAssertFalse(missing.isReached)
        XCTAssertEqual(PersonalGoals.Progress(kind: .steps, value: 4000, target: 8000).fraction, 0.5)
        XCTAssertTrue(PersonalGoals.Progress(kind: .steps, value: 9000, target: 8000).isReached)
    }
}
