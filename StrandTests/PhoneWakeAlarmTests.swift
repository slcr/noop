import XCTest
@testable import Strand

/// The iPhone wake alarm (AlarmKit) must ring at exactly the schedule the strap alarm buzzes at:
/// the base time, the per-day overrides and the alarm weekdays. `ringTimes` is the pure translation of
/// that schedule into the weekly alarms the system is given.
final class PhoneWakeAlarmTests: XCTestCase {
    typealias Ring = PhoneWakeAlarm.RingTime

    func testEmptyWeekdaysMeansOneAlarmEveryDay() {
        XCTAssertEqual(PhoneWakeAlarm.ringTimes(minutes: 7 * 60, weekdays: [], overrides: [:]),
                       [Ring(minute: 420, weekdays: [1, 2, 3, 4, 5, 6, 7])])
    }

    func testOverridesSplitTheirDaysIntoTheirOwnAlarm() {
        // A weekend lie-in at 09:00 on Sat (7) and Sun (1), 06:30 otherwise.
        let rings = PhoneWakeAlarm.ringTimes(minutes: 390, weekdays: [], overrides: [1: 540, 7: 540])
        XCTAssertEqual(rings, [Ring(minute: 390, weekdays: [2, 3, 4, 5, 6]),
                               Ring(minute: 540, weekdays: [1, 7])])
    }

    func testOnlySelectedDaysRingAndOverridesOnOtherDaysAreIgnored() {
        let rings = PhoneWakeAlarm.ringTimes(minutes: 420, weekdays: [2, 4], overrides: [4: 360, 7: 600])
        XCTAssertEqual(rings, [Ring(minute: 360, weekdays: [4]), Ring(minute: 420, weekdays: [2])])
    }

    /// Same rule as `AppModel.nextSmartAlarmDate`: a selection holding only invalid days rings never,
    /// never "every day".
    func testInvalidOnlySelectionRingsOnNoDay() {
        XCTAssertEqual(PhoneWakeAlarm.ringTimes(minutes: 420, weekdays: [0, 9], overrides: [:]), [])
    }

    func testOutOfRangeOverrideFallsBackToTheBaseTime() {
        XCTAssertEqual(PhoneWakeAlarm.ringTimes(minutes: 420, weekdays: [3], overrides: [3: 5000]),
                       [Ring(minute: 420, weekdays: [3])])
    }

    /// Every ring time resolves to the same next instant the strap is armed for.
    func testFirstRingMatchesTheStrapResolver() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 20)))  // Sat
        let overrides = [1: 540]
        let next = try XCTUnwrap(AppModel.nextSmartAlarmDate(minutes: 390, weekdays: [], overrides: overrides,
                                                             from: now, calendar: cal))
        let rings = PhoneWakeAlarm.ringTimes(minutes: 390, weekdays: [], overrides: overrides)
        let dow = cal.component(.weekday, from: next)
        let minute = cal.component(.hour, from: next) * 60 + cal.component(.minute, from: next)
        XCTAssertTrue(rings.contains { $0.minute == minute && $0.weekdays.contains(dow) })
        XCTAssertEqual(dow, 1)
        XCTAssertEqual(minute, 540)
    }
}
