import XCTest

final class WidgetGlanceTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private let now = Date(timeIntervalSince1970: 1_797_850_800)   // 21 Dec 2026, midday in Berlin
    private var today: Int { WidgetSnapshot.localDayNumber(now, calendar: calendar) }

    private func sleep(day: Int, asleep: Int = 442, need: Int = 470) -> SleepGlance {
        SleepGlance(day: day, bed: now, wake: now, asleepMin: asleep, needMin: need, deepMin: 90, remMin: 100,
                    lightMin: 252, awakeMin: 8, segments: [], nights: [])
    }

    func testWeekKeepsEmptySlotsAndDropsOtherDays() {
        let values = [DayValue(day: 93, value: 1), DayValue(day: 94, value: 2), DayValue(day: 98, value: 3),
                      DayValue(day: 100, value: 4), DayValue(day: 101, value: 5)]
        XCTAssertEqual(DayValue.week(values, endingOn: 100), [2, nil, nil, nil, 3, nil, 4])
    }

    func testAverageLeavesOutTodayAndEmptyDays() {
        XCTAssertEqual(DayValue.averageBeforeToday([1_000, nil, 3_000, nil, nil, nil, 50]), 2_000)
        XCTAssertNil(DayValue.averageBeforeToday([nil, nil, nil, nil, nil, nil, 50]))
    }

    /// After midnight yesterday's count must not stand under today.
    func testYesterdaysStepsMoveOutOfTodaysSlot() {
        XCTAssertNil(DayValue.week([DayValue(day: today, value: 6_000)], endingOn: today + 1)[6])
    }

    func testANightIsShownForOneMoreDayThenDropped() {
        var snapshot = WidgetSnapshot.unavailable
        XCTAssertNil(snapshot.currentSleep(now: now, calendar: calendar))
        for (age, shown) in [(0, true), (1, true), (2, false), (-1, false)] {
            snapshot.sleep = sleep(day: today - age)
            XCTAssertEqual(snapshot.currentSleep(now: now, calendar: calendar) != nil, shown, "age \(age)")
        }
    }

    func testBalanceTreatsAFewMinutesAsMet() {
        XCTAssertEqual(sleep(day: 1).balanceMin, -28)
        XCTAssertEqual(sleep(day: 1, asleep: 500).balanceMin, 30)
        XCTAssertEqual(sleep(day: 1, asleep: 466).balanceMin, 0)
    }

    func testNewGlancesCountAsRenderedContentAndOldSnapshotsStillDecode() throws {
        let old = WidgetSnapshot.unavailable
        var next = old
        next.steps = StepsGlance(counts: [DayValue(day: today, value: 10)], goal: nil, source: .phone)
        XCTAssertTrue(WidgetSnapshot.renderedContentChanged(from: old, to: next))

        let json = Data(#"{"bonded":true,"updated":0}"#.utf8)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: json)
        XCTAssertNil(decoded.sleep)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(next)), next)
    }
}
