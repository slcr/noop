import XCTest
@testable import StrandAnalytics

final class TimelineDayTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    func testPlansFallOnTheirDays() {
        XCTAssertTrue(TimelineDay.isPlanned(on: "2026-12-21", weekday: 2, planDay: "2026-12-21", weekdayMask: 0))
        XCTAssertFalse(TimelineDay.isPlanned(on: "2026-12-22", weekday: 3, planDay: "2026-12-21", weekdayMask: 0))
        // Mondays and Fridays, from the 21st.
        let mask = 1 << 1 | 1 << 5
        XCTAssertTrue(TimelineDay.isPlanned(on: "2026-12-25", weekday: 6, planDay: "2026-12-21", weekdayMask: mask))
        XCTAssertFalse(TimelineDay.isPlanned(on: "2026-12-22", weekday: 3, planDay: "2026-12-21", weekdayMask: mask))
        XCTAssertFalse(TimelineDay.isPlanned(on: "2026-12-14", weekday: 2, planDay: "2026-12-21", weekdayMask: mask))
    }

    func testAnEntryAnswersTheMorningAfter() {
        XCTAssertEqual(TimelineDay.journalDate(for: at(20, 19), calendar: calendar), at(21, 0))
        XCTAssertEqual(TimelineDay.journalDate(for: at(21, 1), calendar: calendar), at(21, 0))
        XCTAssertEqual(TimelineDay.journalDate(for: at(21, 4), calendar: calendar), at(22, 0))
    }

    func testJournalQuestions() {
        func q(_ kind: TimelineKind, _ name: String? = nil, _ hour: Int) -> String? {
            TimelineDay.journalQuestion(kind: kind, name: name, start: at(20, hour), calendar: calendar)
        }
        XCTAssertEqual(q(.sauna, nil, 10), "Did you use a sauna?")
        XCTAssertEqual(q(.alcohol, "wine", 13), "Did you drink any alcohol?")
        XCTAssertNil(q(.coffee, nil, 9))
        XCTAssertEqual(q(.coffee, nil, 17), "Did you have caffeine late in the day?")
        XCTAssertNil(q(.meal, "Lunch", 13))
        XCTAssertEqual(q(.meal, "Snack", 22), "Did you eat close to bedtime?")
        XCTAssertEqual(q(.supplement, "Magnesium", 8), "Did you take magnesium?")
        XCTAssertNil(q(.supplement, "Creatine", 8))
        XCTAssertNil(q(.water, nil, 23))
    }

    func testQuickAdds() {
        XCTAssertEqual(TimelineDay.quickAdds([], defaults: ["water", "coffee", "meal"], limit: 2), ["water", "coffee"])
        XCTAssertEqual(TimelineDay.quickAdds(["tea", "sauna", "tea", "sauna", "tea", "once"], defaults: ["water", "tea"], limit: 4),
                       ["tea", "sauna", "water"])
    }

    func testSpansMergeAndClip() {
        let day = DateInterval(start: at(20, 0), end: at(21, 0))
        let merged = TimelineDay.merged([at(20, 6)...at(20, 7), at(19, 23)...at(20, 6), at(20, 23)...at(21, 6), at(19, 1)...at(19, 2)], in: day)
        XCTAssertEqual(merged, [DateInterval(start: at(20, 0), end: at(20, 7)), DateInterval(start: at(20, 23), end: at(21, 0))])
    }

    func testGaps() {
        let gaps = TimelineDay.gaps([at(20, 0)...at(20, 7), at(20, 8)...at(20, 8), at(20, 12)...at(20, 13)],
                                    from: at(20, 0), until: at(20, 16))
        XCTAssertEqual(gaps, [DateInterval(start: at(20, 8), end: at(20, 12)), DateInterval(start: at(20, 13), end: at(20, 16))])
        XCTAssertEqual(TimelineDay.gaps([], from: at(20, 0), until: at(20, 1)), [])
        // An entry later than `until` (a plan for tonight) does not open a gap past it.
        XCTAssertEqual(TimelineDay.gaps([at(20, 21)...at(20, 21)], from: at(20, 7), until: at(20, 10)),
                       [DateInterval(start: at(20, 7), end: at(20, 10))])
    }
}
