import XCTest
import CoreBluetooth
import WhoopProtocol
import WhoopStore
@testable import Strand

/// A strap that has stopped syncing for hours gets one notice, folded into the stale-battery path (#2556).
///
/// The battery warning needs a LOW last reading, so a strap that is healthy but whose offload keeps being
/// killed never produced anything. This asks the narrower question "when did NOOP last bank a row", and
/// states only that.
final class BatteryNotifierStaleSyncTests: XCTestCase {

    private typealias Notice = BatteryNotifier.Notice

    private let now = Date(timeIntervalSince1970: 1_790_000_000)
    private func ago(hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    private func notice(soc: Int? = 60,
                        row: Date?,
                        btOff: Bool = false,
                        notifiedFor: Date? = nil,
                        batteryTs: Int? = nil,
                        charging: Bool? = false,
                        lowWarnedFor: Int? = nil) -> Notice? {
        BatteryNotifier.strapNotSeenNotice(lastSocPct: soc,
                                           lastBankedRow: row,
                                           now: now,
                                           bluetoothKnownOff: btOff,
                                           alreadyNotifiedFor: notifiedFor,
                                           lastBatteryTsSec: batteryTs,
                                           lastCharging: charging,
                                           alreadyWarnedLowForTsSec: lowWarnedFor)
    }

    func testThresholdIsSixHours() {
        XCTAssertEqual(BatteryNotifier.staleSyncThresholdSeconds, 6 * 3600)
    }

    func testSevenHoursWithNoLowBatteryIsSyncStalled() {
        let row = ago(hours: 7)
        XCTAssertEqual(notice(row: row), .syncStalled(since: row))
    }

    func testFiveHoursIsNotStalled() {
        XCTAssertNil(notice(row: ago(hours: 5)))
    }

    func testBluetoothKnownOffIsSilent() {
        XCTAssertNil(notice(row: ago(hours: 7), btOff: true))
    }

    func testAlreadyNotifiedForThisGapIsSilent() {
        let row = ago(hours: 7)
        XCTAssertNil(notice(row: row, notifiedFor: row))
    }

    func testANewerBankedRowIsANewGap() {
        let row = ago(hours: 7)
        XCTAssertEqual(notice(row: row, notifiedFor: ago(hours: 30)), .syncStalled(since: row))
    }

    func testNeverSyncedIsSilent() {
        XCTAssertNil(notice(row: nil))
    }

    func testARowFromTheFutureIsAClockProblemNotAStall() {
        XCTAssertNil(notice(row: now.addingTimeInterval(3600)))
    }

    /// Low battery wins when both apply, and is the only notice: one fact, one notification.
    func testLowBatteryAndSevenHoursIsLowBatteryOnly() {
        let row = ago(hours: 7)
        let batteryTs = Int(row.timeIntervalSince1970)
        XCTAssertEqual(notice(soc: 11, row: row, batteryTs: batteryTs), .lowBattery)
    }

    /// The low-battery notice already went out for this reading: the gap is already explained, so the
    /// stall notice must not be a second notification for it.
    func testLowBatteryAlreadyWarnedDoesNotFallThroughToSyncStalled() {
        let row = ago(hours: 7)
        let batteryTs = Int(row.timeIntervalSince1970)
        XCTAssertNil(notice(soc: 11, row: row, batteryTs: batteryTs, lowWarnedFor: batteryTs))
    }

    /// Today's behaviour is unchanged: a low reading warns on the stale-battery window (2 h), long before
    /// the stall threshold, and Bluetooth being off does not silence it.
    func testLowBatteryStillFiresAtTwoHoursEvenWithBluetoothOff() {
        let batteryTs = Int(ago(hours: 3).timeIntervalSince1970)
        XCTAssertEqual(notice(soc: 11, row: ago(hours: 3), btOff: true, batteryTs: batteryTs), .lowBattery)
    }

    func testAChargingLowReadingDoesNotMaskASyncStall() {
        let row = ago(hours: 7)
        XCTAssertEqual(notice(soc: 11, row: row, batteryTs: Int(row.timeIntervalSince1970), charging: true),
                       .syncStalled(since: row))
    }

    /// A cold background wake reports `.unknown` until the first callback: that is not "off".
    func testOnlyPoweredOffAndUnsupportedCountAsKnownOff() {
        XCTAssertFalse(BatteryNotifier.isBluetoothKnownOff(.unknown))
        XCTAssertFalse(BatteryNotifier.isBluetoothKnownOff(.resetting))
        XCTAssertFalse(BatteryNotifier.isBluetoothKnownOff(.unauthorized))
        XCTAssertFalse(BatteryNotifier.isBluetoothKnownOff(.poweredOn))
        XCTAssertTrue(BatteryNotifier.isBluetoothKnownOff(.poweredOff))
        XCTAssertTrue(BatteryNotifier.isBluetoothKnownOff(.unsupported))
    }

    func testSinceLabelNamesTheDayOnlyWhenItIsNotToday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let locale = Locale(identifier: "en_US")
        let today = Date(timeIntervalSince1970: 1_790_000_000)          // 2026-09-21 14:13 UTC
        let earlierToday = today.addingTimeInterval(-3600)
        let yesterday = today.addingTimeInterval(-26 * 3600)
        let same = BatteryNotifier.syncStalledSinceLabel(earlierToday, now: today, calendar: cal, locale: locale)
        let other = BatteryNotifier.syncStalledSinceLabel(yesterday, now: today, calendar: cal, locale: locale)
        XCTAssertFalse(same.contains("Sep"), same)
        XCTAssertTrue(other.contains("Sep"), other)
    }

    /// A connected strap is mid-sync, so a stale newest row (a backlog drain banks oldest-first) must not
    /// raise the notice or record that it did.
    func testConnectedStrapNeverRaisesSyncStalledNotice() {
        let key = "behavior.syncStalledNotifiedRow"
        let d = UserDefaults.standard
        d.removeObject(forKey: key)
        defer { d.removeObject(forKey: key) }
        let now = 1_790_000_000
        BatteryNotifier.onStrapNotSeen(lastSocPct: nil, lastTsSec: nil, lastCharging: nil, nowSec: now,
                                       connected: true, enabled: true,
                                       lastBankedRow: Date(timeIntervalSince1970: TimeInterval(now - 7 * 3600)))
        XCTAssertNil(d.object(forKey: key))
    }

    /// A background wake asks before the repository has followed the registry to the active strap. The
    /// default id still holds rows from before the strap was paired; those must not read as "last data".
    @MainActor
    func testNewestDataIsTheActiveStrapsBeforeTheRepositoryAdoptsIt() async throws {
        let store = try await WhoopStore.inMemory()
        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        try registry.add(PairedDevice(id: "my-whoop", brand: "WHOOP", model: "WHOOP", sourceKind: .liveBLE,
            capabilities: [.hr], status: .paired, addedAt: 1, lastSeenAt: 1))
        try registry.add(PairedDevice(id: "whoop-new", brand: "WHOOP", model: "5.0", sourceKind: .liveBLE,
            capabilities: [.hr], status: .active, addedAt: 2, lastSeenAt: 2))
        let now = 1_790_000_000, old = now - 12 * 86_400
        for (id, ts, soc) in [("my-whoop", old, 9.0), ("whoop-new", now - 180, 80.0)] {
            _ = try await store.insert(Streams(hr: [HRSample(ts: ts, bpm: 60)],
                battery: [BatterySample(ts: ts, soc: soc, mv: nil, charging: nil)]), deviceId: id)
        }
        let repo = Repository(deviceId: "my-whoop")
        repo.setStoreForTesting(store)
        let newest = await repo.latestBankedRowTs()
        let battery = await repo.latestBattery()
        let active = await repo.persistedActiveDevice()
        XCTAssertEqual(newest, now - 180)
        XCTAssertEqual(battery?.ts, now - 180)
        XCTAssertEqual(active?.id, "whoop-new")
    }
}
