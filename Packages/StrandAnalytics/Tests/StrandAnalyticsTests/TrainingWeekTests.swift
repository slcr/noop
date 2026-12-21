import XCTest
import WhoopStore
@testable import StrandAnalytics

final class TrainingWeekTests: XCTestCase {

    /// Monday-first weeks in a zone with clock changes.
    private var calendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func row(_ start: Date, _ sport: String = "Running", minutes: Double = 30, km: Double? = nil,
                     hr: Int? = nil, effort: Double? = nil) -> WorkoutRow {
        let ts = Int(start.timeIntervalSince1970)
        return WorkoutRow(startTs: ts, endTs: ts + Int(minutes * 60), sport: sport, source: "manual",
                          durationS: minutes * 60, energyKcal: nil, avgHr: hr, maxHr: nil, strain: effort,
                          distanceM: km.map { $0 * 1000 }, zonesJSON: nil, notes: nil, steps: nil)
    }

    // MARK: - Weekly streak

    func testWeeklyStreakKeepsTheRunWhileTheWeekIsStillOpen() {
        func streak(_ counts: [Int], _ goal: Int = 3) -> StreakCalculator.WeeklyStreak? {
            StreakCalculator.weekly(counts: counts, goal: goal)
        }
        XCTAssertEqual(streak([1, 3, 4, 2, 5]), .init(weeks: 2, remaining: 2))
        XCTAssertEqual(streak([3, 3, 4, 2, 5]), .init(weeks: 3, remaining: 0))
        XCTAssertEqual(streak([5, 0, 4]), .init(weeks: 1, remaining: 0), "a missed week ends the run")
        XCTAssertEqual(streak([0, 2, 4]), .init(weeks: 0, remaining: 3))
        XCTAssertEqual(streak([]), .init(weeks: 0, remaining: 3))
        XCTAssertEqual(streak([1, 3, 4, 2, 5], 2), .init(weeks: 4, remaining: 1))
        XCTAssertNil(streak([9, 9], 0), "no goal, no streak")
    }

    func testCountsWalkBackWeekByWeekThroughGapsAndTheNewYear() {
        let now = date(2027, 1, 6)
        let rows = [row(date(2027, 1, 4, 0)), row(date(2027, 1, 3, 23)), row(date(2026, 12, 28)),
                    row(date(2026, 12, 15)), row(date(2027, 1, 12))]
        XCTAssertEqual(TrainingWeek.counts(rows, now: now, calendar: calendar), [1, 2, 0, 1])
        XCTAssertEqual(TrainingWeek.counts([], now: now, calendar: calendar), [0])
    }

    func testCountsAgreeWithTheGoalsWeek() {
        let now = date(2026, 12, 17)
        let rows = (10...20).map { row(date(2026, 12, $0, 0)) }
        let week = TrainingWeek.week(containing: now, calendar: calendar)
        let goals = PersonalGoals.week(rows, from: Int(week.start.timeIntervalSince1970),
                                       to: Int(week.end.timeIntervalSince1970))
        XCTAssertEqual(TrainingWeek.counts(rows, now: now, calendar: calendar).first, goals.workouts)
        XCTAssertEqual(TrainingWeek.summary(rows, containing: now, calendar: calendar).minutes, goals.activeMinutes)
    }

    // MARK: - The week

    func testSummarySplitsWeightsAndCardioByDay() {
        let rows = [row(date(2026, 12, 14, 0), "Strength Training", minutes: 45), row(date(2026, 12, 14), minutes: 20),
                    row(date(2026, 12, 20, 23), "Cycling", minutes: 60), row(date(2026, 12, 21, 0))]
        let week = TrainingWeek.summary(rows, containing: date(2026, 12, 16), calendar: calendar)
        XCTAssertEqual(week.days.map(\.sessions), [2, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(week.strengthMinutes, 45)
        XCTAssertEqual(week.cardioMinutes, 80)
        XCTAssertEqual(week.days[0].minutes, 65)
        XCTAssertEqual(TrainingWeek.summary(rows, containing: date(2026, 12, 21), offset: -1, calendar: calendar), week)
    }

    func testClockChangeKeepsEachWorkoutOnItsDay() {
        // Clocks go back on Sunday 25 October 2026 and forward on Sunday 29 March 2026.
        for sunday in [date(2026, 10, 25, 23), date(2026, 3, 29, 23)] {
            let week = TrainingWeek.summary([row(sunday)], containing: sunday, calendar: calendar)
            XCTAssertEqual(week.days.map(\.sessions), [0, 0, 0, 0, 0, 0, 1])
        }
        let midnight = date(2026, 3, 30, 0)
        XCTAssertEqual(TrainingWeek.summary([row(midnight)], containing: midnight, calendar: calendar).days[0].sessions, 1)
    }

    func testTimeBySportPutsTheMostTimeFirst() {
        let day = date(2026, 12, 14)
        let time = TrainingWeek.timeBySport([row(day, "Yoga", minutes: 20), row(day, "Running", minutes: 30),
                                             row(day, "running", minutes: 25)]) { $0.sport.capitalized }
        XCTAssertEqual(time.map(\.sport), ["Running", "Yoga"])
        XCTAssertEqual(time[0].minutes, 55)
        XCTAssertEqual(time[0].sessions, 2)
    }

    // MARK: - Records

    func testRecordsNeedHistoryAndMustBeatIt() {
        let week = TrainingWeek.week(containing: date(2026, 12, 16), calendar: calendar)
        let history = (1...3).map { row(date(2026, 11, $0), minutes: 40, km: 5 + Double($0)) }
        func records(_ rows: [WorkoutRow]) -> [TrainingWeek.Record] {
            TrainingWeek.records(rows, in: week, calendar: calendar) { $0.sport }
        }
        let long = row(date(2026, 12, 15), minutes: 40, km: 9)
        XCTAssertEqual(records(history + [long]).map(\.kind), [.distance], "an equal duration is no record")
        XCTAssertEqual(records(history + [long]).first?.value, 9000)
        XCTAssertTrue(records(Array(history.prefix(2)) + [long]).isEmpty, "two sessions are no history")
        XCTAssertTrue(records(history + [row(date(2026, 12, 15), minutes: 30, km: 8)]).isEmpty)
        XCTAssertTrue(records(history + [row(date(2026, 12, 15), "Rowing", minutes: 300, km: 90)]).isEmpty)
        XCTAssertEqual(records(history + [row(date(2025, 12, 1), km: 30), long]).count, 1,
                       "a session over a year old no longer stands in the way")
        XCTAssertEqual(records(history + [long, row(date(2026, 12, 17), minutes: 40, km: 11)]).map(\.value), [11_000])
    }

    // MARK: - Session comparison

    func testComparisonNeedsThreeEarlierSessions() {
        let today = row(date(2026, 12, 20), km: 6, hr: 150)
        let earlier = (1...7).map { row(date(2026, 12, $0), minutes: Double(20 + $0), km: 5, hr: 140 + $0) }
        XCTAssertNil(SessionComparison.compare(today, with: Array(earlier.prefix(2)) + [today]))
        XCTAssertNil(SessionComparison.compare(earlier[2], with: earlier), "later sessions do not count")
        XCTAssertEqual(SessionComparison.compare(today, with: Array(earlier.prefix(3)))?.sessions, 3)

        let result = SessionComparison.compare(today, with: earlier + [today])
        XCTAssertEqual(result?.sessions, 5)
        XCTAssertEqual(result?.lines.map(\.metric), [.pace, .duration, .averageHR])
        XCTAssertEqual(result?.lines[0].value, 300)
        XCTAssertEqual(result?.lines[1].earlier, [23, 24, 25, 26, 27])
        XCTAssertEqual(result?.lines[2].average, 145)
    }

    func testComparisonFollowsWhatTheSportRecords() {
        let rides = (1...4).map { row(date(2026, 12, $0), "Cycling", minutes: 60, km: 20 + Double($0), effort: 50) }
        let ride = SessionComparison.compare(rides[3], with: rides)
        XCTAssertEqual(ride?.lines.map(\.metric), [.speed, .duration, .effort])
        XCTAssertEqual(ride?.lines[0].value ?? 0, 24, accuracy: 1e-9)

        // Only two of the earlier sessions have a heart rate: too few for an average.
        let lifts = (1...4).map { row(date(2026, 12, $0), "Strength Training", hr: $0 > 1 ? 110 : nil) }
        XCTAssertEqual(SessionComparison.compare(lifts[3], with: lifts)?.lines.map(\.metric), [.duration])
    }
}
