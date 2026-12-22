import XCTest
@testable import WhoopStore

/// Which device a live link's samples belong to (#1881).
///
/// The reported failure is the first case here: with an Oura ring active and a WHOOP merely paired, a
/// WHOOP connection filed 770 `stepSample` and 770 `gravitySample` rows under the ring's id. A ring has no
/// pedometer and no accelerometer, so 100% of those rows were misattributed — and because `hrSample` is
/// written by both paths under one id, contamination there cannot be separated after the fact.
final class SourceIdentityTests: XCTestCase {

    private func row(_ id: String, _ brand: String, _ peripheralId: String?) -> PairedDevice {
        PairedDevice(id: id, brand: brand, model: "m", peripheralId: peripheralId,
                     sourceKind: .liveBLE, capabilities: [.hr], status: .paired,
                     addedAt: 0, lastSeenAt: 0)
    }

    private lazy var ring = row("oura-abc", "Oura", "AA:BB:CC:DD:EE:01")
    private lazy var strap = row("whoop-123", "WHOOP", "AA:BB:CC:DD:EE:02")

    /// The reported bug: the ring is active, the STRAP connected, so the strap's id must win.
    func testStrapConnectingWhileRingActiveIsAttributedToTheStrap() {
        XCTAssertEqual(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:02",
                                              rows: [ring, strap], currentId: "oura-abc"), "whoop-123")
    }

    /// The legacy single-WHOOP path, and the reason this returns nil rather than guessing: the seeded row
    /// has not adopted an address yet. The coordinator adopts one on this same connect, so the NEXT connect
    /// resolves — and until then the id stays exactly what it is today.
    func testUnadoptedRowLeavesTheIdAlone() {
        let legacy = row("my-whoop", "WHOOP", nil)
        XCTAssertNil(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:02",
                                            rows: [legacy], currentId: "my-whoop"))
    }

    /// No row carries this address — an unknown strap must never claim an existing device's id.
    func testUnknownAddressLeavesTheIdAlone() {
        XCTAssertNil(SourceIdentity.resolve(address: "FF:FF:FF:FF:FF:FF",
                                            rows: [ring, strap], currentId: "oura-abc"))
    }

    /// The inverse of the bug. If a non-WHOOP row somehow matches, re-pointing the WHOOP path's id at it
    /// would file strap samples under a ring — exactly what #1881 reports, arrived at from the other side.
    func testNonWhoopMatchNeverClaimsTheStrapsSamples() {
        XCTAssertNil(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:01",
                                            rows: [ring, strap], currentId: "whoop-123"))
    }

    /// Already correct — the common path — must not write.
    func testIdAlreadyCorrectResolvesToNothing() {
        XCTAssertNil(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:02",
                                            rows: [ring, strap], currentId: "whoop-123"))
    }

    /// Neither OS guarantees the case of a UUID string or a MAC, and old rows may carry either.
    func testAddressMatchingIsCaseInsensitive() {
        XCTAssertEqual(SourceIdentity.resolve(address: "aa:bb:cc:dd:ee:02",
                                              rows: [ring, strap], currentId: "oura-abc"), "whoop-123")
    }

    /// A blank address is a missing address, not a wildcard that matches a blank stored value.
    func testBlankAddressLeavesTheIdAlone() {
        let blank = row("whoop-blank", "WHOOP", "")
        XCTAssertNil(SourceIdentity.resolve(address: "", rows: [blank], currentId: "oura-abc"))
        XCTAssertNil(SourceIdentity.resolve(address: nil, rows: [blank], currentId: "oura-abc"))
        // Whitespace is blank.
        let spaces = row("whoop-spaces", "WHOOP", "   ")
        XCTAssertNil(SourceIdentity.resolve(address: "   ", rows: [spaces], currentId: "oura-abc"))
    }

    /// The legacy id is a WHOOP by id even though its brand was never guaranteed.
    func testLegacyRowCountsAsWhoop() {
        let legacy = row("my-whoop", "", "AA:BB:CC:DD:EE:03")
        XCTAssertEqual(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:03",
                                              rows: [legacy], currentId: "oura-abc"), "my-whoop")
    }

    /// A strap removed and re-added keeps its old row (archived, data kept) carrying the SAME peripheral id
    /// as the new one. First-match used to pick the archived row, filing every new sample under a device the
    /// user had removed. Removed rows never claim a link.
    func testRemovedRowNeverClaimsTheLink() {
        var removed = row("my-whoop", "WHOOP", "AA:BB:CC:DD:EE:02")
        removed.status = .archived
        XCTAssertEqual(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:02",
                                              rows: [removed, strap], currentId: "whoop-123"), nil)
        XCTAssertEqual(SourceIdentity.resolve(address: "AA:BB:CC:DD:EE:02",
                                              rows: [removed, strap], currentId: "my-whoop"), "whoop-123")
    }

    // MARK: - Two WHOOPs of different generations

    private func whoop(_ id: String, _ model: String, _ address: String?, _ status: DeviceStatus = .paired) -> PairedDevice {
        PairedDevice(id: id, brand: "WHOOP", model: model, peripheralId: address, sourceKind: .liveBLE,
                     capabilities: [.hr], status: status, addedAt: 0, lastSeenAt: 0)
    }

    func testAnotherRegisteredStrapIsNotTheActiveOne() {
        let four = whoop("my-whoop", "WHOOP 4.0", "44")
        for own in ["55", nil] {   // with its own address, and after that address was cleared
            let rows = [four, whoop("whoop-5", "5.0 MG", own, .active)]
            XCTAssertTrue(SourceIdentity.isOtherStrap(address: "44", rows: rows, activeId: "whoop-5"))
            XCTAssertFalse(SourceIdentity.isOtherStrap(address: "55", rows: rows, activeId: "whoop-5"))
        }
        XCTAssertTrue(SourceIdentity.isOtherStrap(
            address: "44", rows: [whoop("my-whoop", "WHOOP 4.0", "44", .archived), whoop("whoop-5", "5.0 MG", nil, .active)],
            activeId: "whoop-5"), "a removed WHOOP 4 stays out")
    }

    /// Removing a strap and adding it again must not lock it out, whatever the old row is labelled.
    func testAReAddedStrapIsNotLockedOutByItsRemovedRow() {
        for model in ["5.0 MG", "WHOOP"] {
            let rows = [whoop("old", model, "55", .archived), whoop("new", "5.0 MG", nil, .active)]
            XCTAssertFalse(SourceIdentity.isOtherStrap(address: "55", rows: rows, activeId: "new"))
        }
    }

    func testAnAddressSavedOnTheWrongStrapIsReleased() async throws {
        let store = try await WhoopStore.inMemory()
        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        try registry.add(whoop("my-whoop", "WHOOP 4.0", "44"))
        try registry.add(whoop("whoop-5", "5.0 MG", "44"))
        try registry.setActive("whoop-5")

        XCTAssertEqual(try registry.releaseMisassignedAddress(lastFamily: .whoop4)?.id, "whoop-5")
        let rows = try registry.all()
        XCTAssertNil(rows.first { $0.id == "whoop-5" }?.peripheralId)
        XCTAssertEqual(rows.first { $0.id == "my-whoop" }?.peripheralId, "44")
        XCTAssertNil(try registry.releaseMisassignedAddress(lastFamily: .whoop5), "nothing left to repair")
    }

    func testSharedAddressRepairFollowsTheEvidence() {
        let rows = [whoop("my-whoop", "WHOOP 4.0", "44"), whoop("whoop-5", "5.0 MG", "44", .active)]
        XCTAssertEqual(SourceIdentity.misassignedRow(rows: rows, lastFamily: .whoop5)?.id, "my-whoop")
        XCTAssertEqual(SourceIdentity.misassignedRow(rows: rows, lastFamily: nil)?.id, "whoop-5")
        XCTAssertNil(SourceIdentity.misassignedRow(
            rows: [whoop("a", "WHOOP", "55"), whoop("b", "5.0 MG", "55", .active)], lastFamily: .whoop4),
            "one strap registered twice is not a mix-up")
    }
}
