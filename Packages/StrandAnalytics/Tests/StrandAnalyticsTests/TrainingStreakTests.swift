import XCTest
@testable import StrandAnalytics

final class TrainingStreakTests: XCTestCase {
    // 2026-12-21 is a Monday.
    private func run(_ trained: [Int], charge: [Int: Double] = [:], today: Int) -> TrainingStreak.Result {
        func key(_ d: Int) -> String { String(format: "2026-12-%02d", d) }
        return TrainingStreak.evaluate(trained: Set(trained.map(key)),
                                       charge: Dictionary(uniqueKeysWithValues: charge.map { (key($0), $1) }),
                                       today: key(today))
    }

    func testRestAfterTrainingHoldsTheStreakWithoutGrowingIt() {
        let r = run([14, 16, 18], today: 19)
        XCTAssertEqual(r.current, 3)
        XCTAssertEqual(r.days.map(\.state), [.missed, .trained, .rest, .trained, .rest, .trained, .rest])
        XCTAssertTrue(r.freezeLeft)
    }

    func testOneFreezeAWeekCoversOneMissedDay() {
        // Wed 16 trained, Thu rest, Fri frozen, Sat missed.
        XCTAssertEqual(run([14, 16, 19], today: 19).current, 3)
        let broken = run([14, 16], today: 20)
        XCTAssertEqual(broken.current, 0)
        XCTAssertEqual(broken.longest, 2)
        XCTAssertEqual(broken.days.suffix(3).map(\.state), [.frozen, .missed, .open])
        XCTAssertFalse(broken.freezeLeft)
    }

    func testTheFreezeComesBackWithTheNewWeek() {
        // Sat trained, Sun rest, Mon frozen: last week's freeze went on Fri 11.
        let r = run([9, 12, 14, 16, 19, 22], today: 22)
        XCTAssertEqual(r.current, 6)
        XCTAssertFalse(r.freezeLeft)
        XCTAssertTrue(run([9, 12, 14, 16, 19], today: 21).freezeLeft)
    }

    func testRedChargeEarnsRestDays() {
        XCTAssertEqual(run([14], charge: [16: 20, 17: 25, 18: 30], today: 19).current, 1)
        XCTAssertEqual(run([14], charge: [16: 80, 17: 80, 18: 80], today: 19).current, 0)
    }

    func testTodayNeverEndsAStreakAndNothingStartsWithoutTraining() {
        let r = run([14, 16], today: 18)
        XCTAssertEqual(r.current, 2)
        XCTAssertEqual(r.days.last?.state, .open)
        let empty = run([], today: 18)
        XCTAssertEqual(empty.current, 0)
        XCTAssertEqual(empty.days.count, 7)
        XCTAssertTrue(empty.freezeLeft)
    }

    func testAWorkoutDatedAheadIsIgnored() {
        XCTAssertEqual(run([18, 25], today: 18).current, 1)
    }

    func testDayKeysCrossMonthsAndYears() {
        let r = TrainingStreak.evaluate(trained: ["2026-12-31", "2027-01-02"], charge: [:], today: "2027-01-02")
        XCTAssertEqual(r.current, 2)
        XCTAssertEqual(r.days.map(\.key).suffix(3), ["2026-12-31", "2027-01-01", "2027-01-02"])
    }
}
