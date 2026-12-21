import XCTest
import WhoopStore
@testable import StrandAnalytics

final class WeeklyQuestsTests: XCTestCase {
    private func week(sleep: [Double] = [], steps: [Double] = [], workouts: Int = 0, strength: Int = 0,
                      minutes: Double = 0) -> WeeklyQuests.Week {
        var training = PersonalGoals.Week()
        training.workouts = workouts
        training.strength = strength
        training.activeMinutes = minutes
        return .init(sleepHours: sleep, steps: steps, training: training)
    }

    func testTargetsSitOneStepAboveTheUsualWeek() {
        let past = Array(repeating: week(sleep: [7.5, 7.5, 7.5, 7, 7, 6, 6.5], steps: Array(repeating: 8100, count: 3)
                                         + Array(repeating: 7000, count: 4), workouts: 3, strength: 2), count: 4)
        let quests = WeeklyQuests.derive(current: week(sleep: [7.2, 6], steps: [9000], workouts: 1, strength: 1),
                                         past: past)
        XCTAssertEqual(quests.map(\.kind), [.sleepNights, .strength, .stepDays])
        XCTAssertEqual(quests[0].threshold, 7)
        XCTAssertEqual(quests[0].target, 6)   // five nights reached 7 h
        XCTAssertEqual(quests[0].value, 1)
        XCTAssertEqual(quests[1].target, 3)
        XCTAssertEqual(quests[1].value, 1)
        XCTAssertEqual(quests[2].threshold, 7500)
        XCTAssertEqual(quests[2].target, 4)
        XCTAssertEqual(quests[2].value, 1)
    }

    func testTargetsMoveWithTheBaseline() {
        for (sessions, target) in [(1, 2.0), (3, 4), (5, 6), (6, 6), (9, 6)] {
            let past = Array(repeating: week(workouts: sessions), count: 4)
            let quests = WeeklyQuests.derive(current: week(), past: past)
            XCTAssertEqual(quests.first { $0.kind == .workouts }?.target, target)
        }
        for (hours, bar) in [(5.0, 6.5), (6.9, 6.5), (7.2, 7.0), (9.5, 8.0)] {
            let past = Array(repeating: week(sleep: Array(repeating: hours, count: 7)), count: 2)
            XCTAssertEqual(WeeklyQuests.derive(current: week(), past: past).first?.threshold, bar)
        }
    }

    func testMinutesStandInForSteps() {
        let past = [100.0, 120, 140, 0].map { week(workouts: 2, minutes: $0) }
        let quest = WeeklyQuests.derive(current: week(workouts: 1, minutes: 66), past: past).last
        XCTAssertEqual(quest?.kind, .activeMinutes)
        XCTAssertEqual(quest?.target, 135)
        XCTAssertEqual(quest?.fraction ?? 0, 66.0 / 135, accuracy: 0.0001)
    }

    func testTooLittleHistoryGivesNoQuest() {
        XCTAssertTrue(WeeklyQuests.derive(current: week(), past: []).isEmpty)
        let thin = [week(sleep: [7, 7, 7], steps: [9000]), week(sleep: Array(repeating: 7, count: 7), workouts: 2)]
        XCTAssertTrue(WeeklyQuests.derive(current: week(), past: thin).isEmpty)
    }

    func testAFullWeekStaysReachable() {
        let past = Array(repeating: week(sleep: Array(repeating: 8.2, count: 7)), count: 4)
        let quest = WeeklyQuests.derive(current: week(sleep: Array(repeating: 8.1, count: 7)), past: past)[0]
        XCTAssertEqual(quest.target, 7)
        XCTAssertTrue(quest.isDone)
    }
}

final class LongTermGoalTests: XCTestCase {
    func testMonthAndYearCountTheirOwnWorkouts() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func ts(_ m: Int, _ d: Int, year: Int = 2026) -> Int {
            Int(calendar.date(from: DateComponents(year: year, month: m, day: d, hour: 9))!.timeIntervalSince1970)
        }
        let rows = [ts(12, 20), ts(12, 1), ts(3, 5), ts(12, 31, year: 2025)].map {
            WorkoutRow(startTs: $0, endTs: $0 + 1800, sport: "Running", source: "t", durationS: 1800,
                       energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: 5000, zonesJSON: nil, notes: nil, steps: nil)
        }
        let now = Date(timeIntervalSince1970: TimeInterval(ts(12, 21)))
        let sums = PersonalGoals.longTerm(rows, now: now, calendar: calendar)
        XCTAssertEqual(sums.workoutsMonth, 2)
        XCTAssertEqual(sums.workoutsYear, 3)
        XCTAssertEqual(sums.kilometresYear, 15, accuracy: 0.001)
        XCTAssertEqual(PersonalGoals.elapsed(.month, now: now, calendar: calendar), 20.375 / 31, accuracy: 0.0001)
    }
}
