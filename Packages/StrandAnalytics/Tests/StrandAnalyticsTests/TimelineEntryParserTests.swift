import XCTest
@testable import StrandAnalytics

final class TimelineEntryParserTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 21) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }
    private func parse(_ s: String, day: Int = 21, now: Date? = nil, h24: Bool = true) -> TimelineEntryParser.Parsed? {
        TimelineEntryParser.parse(s, day: at(0, day: day), now: now ?? at(20, 15), uses24Hour: h24, calendar: calendar)
    }

    func testPlainWordIsNow() {
        let p = parse("coffee")
        XCTAssertEqual(p, .init(kind: .coffee, name: nil, count: 1, millilitres: nil, milligrams: nil,
                                start: at(20, 15), end: nil))
        XCTAssertEqual(parse("Kaffee")?.kind, .coffee)
    }

    func testCountAndTime() {
        let p = parse("2 coffees at 8")
        XCTAssertEqual(p?.kind, .coffee)
        XCTAssertEqual(p?.count, 2)
        XCTAssertEqual(p?.start, at(8))
        XCTAssertEqual(parse("zwei Kaffee um 8 Uhr")?.count, 2)
        XCTAssertEqual(parse("zwei Kaffee um 8 Uhr")?.start, at(8))
        XCTAssertNil(parse("zwei Kaffee um 8 Uhr")?.name)
    }

    func testSpans() {
        for text in ["sauna 19–19:30", "sauna 19:00-19:30", "Sauna von 19 bis 19:30 Uhr", "sauna 7–7:30 pm", "sauna 7pm to 7:30"] {
            let p = parse(text)
            XCTAssertEqual(p?.kind, .sauna, text)
            XCTAssertEqual(p?.start, at(19), text)
            XCTAssertEqual(p?.end, at(19, 30), text)
        }
        XCTAssertEqual(parse("sauna 7–7:30")?.start, at(7))
        XCTAssertEqual(parse("reading 23:30 - 0:15")?.end, at(0, 15, day: 22))
    }

    func testTwelveHourRegionsTakeTheLatestPastTime() {
        XCTAssertEqual(parse("sauna 7–7:30", h24: false)?.start, at(19))
        XCTAssertEqual(parse("sauna 7–7:30", h24: false)?.end, at(19, 30))
        XCTAssertEqual(parse("coffee at 8", now: at(10), h24: false)?.start, at(8))
        XCTAssertEqual(parse("coffee at 8am", h24: false)?.start, at(8))
        XCTAssertEqual(parse("lunch at 12", h24: false)?.start, at(12))
        XCTAssertEqual(parse("walk 11:30-12:15", now: at(14), h24: false)?.end, at(12, 15))
    }

    func testDurationsAndAgo() {
        XCTAssertEqual(parse("sauna 20 min")?.start, at(19, 55))
        XCTAssertEqual(parse("sauna 20 min")?.end, at(20, 15))
        XCTAssertEqual(parse("meditation at 7 for 15 minutes")?.end, at(7, 15))
        XCTAssertEqual(parse("coffee 30 min ago")?.start, at(19, 45))
        XCTAssertEqual(parse("Kaffee vor einer Stunde")?.start, at(19, 15))
        XCTAssertEqual(parse("Kaffee vor einer Stunde")?.kind, .coffee)
    }

    func testAmounts() {
        XCTAssertEqual(parse("500 ml water")?.millilitres, 500)
        XCTAssertEqual(parse("0,5 l Wasser um 9")?.millilitres, 500)
        XCTAssertEqual(parse("water")?.millilitres, nil)
        let magnesium = parse("400 mg magnesium at 21:00")
        XCTAssertEqual(magnesium?.milligrams, 400)
        XCTAssertEqual(magnesium?.name, "magnesium")
        XCTAssertEqual(magnesium?.start, at(21))
    }

    func testNamesAreKeptWhereTheySaySomething() {
        XCTAssertEqual(parse("oat latte at 9")?.name, "oat latte")
        XCTAssertEqual(parse("Lunch")?.name, "Lunch")
        XCTAssertNil(parse("a glass of water")?.name)
        XCTAssertEqual(parse("called mum 18:30"), .init(kind: .other, name: "called mum", count: 1, millilitres: nil,
                                                        milligrams: nil, start: at(18, 30), end: nil))
    }

    func testOtherDays() {
        XCTAssertEqual(parse("sauna yesterday at 18")?.start, at(18, day: 20))
        XCTAssertEqual(parse("Magnesium morgen um 21 Uhr")?.start, at(21, day: 22))
        XCTAssertEqual(parse("coffee", day: 19)?.start, at(20, 15, day: 19))
    }

    func testNothingToRead() {
        XCTAssertNil(parse("   "))
        XCTAssertNil(parse("19:00"))
        XCTAssertEqual(parse("meeting at 45")?.kind, .other)
    }

    func testClockChangeDayKeepsWallTimes() {
        // 2026-03-29: 02:00 becomes 03:00 in Berlin.
        let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 29))!
        let p = TimelineEntryParser.parse("coffee at 9:00", day: day, now: day.addingTimeInterval(20 * 3600),
                                          uses24Hour: true, calendar: calendar)
        XCTAssertEqual(calendar.component(.hour, from: p!.start), 9)
    }
}
