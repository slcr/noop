import Foundation
import WhoopProtocol

/// Which registry device a live BLE link's samples belong to (#1881).
///
/// Split out of `BLEManager` because it is the whole of the decision and none of the CoreBluetooth: BLE
/// behaviour cannot be tested in CI, but *this* can, and it is the part that silently files rows under the
/// wrong device when it is wrong.
///
/// The bug it exists to prevent: `BLEManager` held one `deviceId` meaning "the active device" and reused it
/// as "the device these bytes came from". Those were the same thing only while every registered device was
/// a WHOOP. Once a ring could be active, a WHOOP connection filed its samples — including `stepSample` and
/// `gravitySample`, which only a strap can produce — under the ring's id.
public enum SourceIdentity {

    /// The device id this connection's samples should be stored under, or nil to leave the current id alone.
    ///
    /// Conservative by construction. It returns an id ONLY when a registry row is both matched by peripheral
    /// and a WHOOP, so every uncertain case keeps today's behaviour rather than guessing:
    ///   • `address` nil, or no row carries it → nil. This is the legacy single-WHOOP row before it has
    ///     adopted a `peripheralId`; the coordinator adopts one on this same connect, so the next resolves.
    ///   • the matched row is not a WHOOP → nil. Nothing else should be arriving on the WHOOP delegate, and
    ///     if it does, re-pointing the strap's id at it would be the very bug this prevents.
    ///   • the matched row is already the current id → nil, so there is no write on the common path.
    ///
    /// Matching is case-insensitive: Apple's `CBPeripheral.identifier.uuidString` is uppercase, but that is
    /// not guaranteed by the OS, and a row written by an older build may carry either.
    public static func resolve(address: String?, rows: [PairedDevice], currentId: String) -> String? {
        // BLANK, not merely empty, so the two platforms agree.
        guard let address, !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        // Removed rows are skipped: a re-added strap's archived row carries the same peripheral id.
        guard let row = rows.first(where: {
            guard $0.status != .archived, let pid = $0.peripheralId else { return false }
            return pid.caseInsensitiveCompare(address) == .orderedSame
        }) else { return nil }
        guard isWhoop(row), row.id != currentId else { return nil }
        return row.id
    }

    /// A device is a WHOOP when it is the seeded legacy row or its brand says so. Kept here beside the
    /// resolver rather than reaching into the app target, so this file has no dependency to test around.
    /// Byte-identical to `SourceCoordinator.isWhoop`.
    public static func isWhoop(_ device: PairedDevice) -> Bool {
        device.id == "my-whoop" || device.brand.caseInsensitiveCompare("WHOOP") == .orderedSame
    }

    /// True when `address` belongs to a WHOOP other than the active one, so the active WHOOP must neither
    /// connect to it nor take over its address. Unknown addresses are false: a first connect stays possible.
    ///
    /// A removed row only counts when it is a different WHOOP generation. A re-added strap leaves a removed
    /// row with the same address behind, and that row must not lock the strap out.
    public static func isOtherStrap(address: String?, rows: [PairedDevice], activeId: String) -> Bool {
        guard let address, let active = rows.first(where: { $0.id == activeId }), isWhoop(active),
              !has(active, address) else { return false }
        return rows.contains {
            $0.id != activeId && isWhoop($0) && has($0, address)
                && ($0.status != .archived || differ($0, active))
        }
    }

    /// The row holding an address that is really another strap's: two WHOOPs of different generations cannot
    /// share one. `lastFamily` is the generation NOOP last connected to, so the row of the other generation
    /// is the wrong one. Without it, the active row is: only the active row is ever given a new address.
    public static func misassignedRow(rows: [PairedDevice], lastFamily: DeviceFamily?) -> PairedDevice? {
        for row in rows where isWhoop(row) {
            guard let address = row.peripheralId,
                  let other = rows.first(where: {
                      $0.id != row.id && isWhoop($0) && has($0, address) && differ($0, row)
                  }) else { continue }
            if let lastFamily { return family(row) == lastFamily ? other : row }
            return other.status == .active ? other : row
        }
        return nil
    }

    private static func has(_ row: PairedDevice, _ address: String) -> Bool {
        row.peripheralId?.caseInsensitiveCompare(address) == .orderedSame
    }

    private static func family(_ row: PairedDevice) -> DeviceFamily { .forRegistryModel(row.model) }

    /// Positively different generations. The seeded row's bare "WHOOP" label names none, so it never differs.
    private static func differ(_ a: PairedDevice, _ b: PairedDevice) -> Bool {
        a.model != "WHOOP" && b.model != "WHOOP" && family(a) != family(b)
    }
}
