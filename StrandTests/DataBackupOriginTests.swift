import XCTest
@testable import Strand

/// Pins the cross-platform backup classification: the import path's magic-header check passes for
/// ANY SQLite file, so origin is judged by the migrator's bookkeeping table — GRDB writes
/// `grdb_migrations` (this app), a foreign file carries `room_master_table`. A foreign backup must be
/// rejected rather than silently replacing the GRDB database and stranding the user after the
/// relaunch.
final class DataBackupOriginTests: XCTestCase {

    func testClassifiesByMigratorBookkeepingTable() {
        XCTAssertEqual(DataBackup.backupOrigin(of: ["grdb_migrations", "dailyMetric", "hrSample"]),
                       .mac)
        XCTAssertEqual(DataBackup.backupOrigin(of: ["room_master_table", "daily_metrics"]),
                       .foreign)
        // Neither marker (empty/pre-migration file): fall through to the normal path.
        XCTAssertEqual(DataBackup.backupOrigin(of: ["some_table"]), .unknown)
        XCTAssertEqual(DataBackup.backupOrigin(of: []), .unknown)
    }

    func testThisPlatformWinsWhenBothMarkersPresent() {
        // Degenerate both-present case: restoring here is the less destructive read.
        XCTAssertEqual(DataBackup.backupOrigin(of: ["grdb_migrations", "room_master_table"]),
                       .mac)
    }

    func testOlderForeignLayoutDetectedByMetadataPair() {
        // Older foreign backups without `room_master_table` still carry the metadata +
        // sqlite_sequence duo — flag those too.
        XCTAssertEqual(DataBackup.backupOrigin(of: ["android_metadata", "sqlite_sequence", "daily_metrics"]),
                       .foreign)
        // The metadata table alone stays unknown — don't over-reject.
        XCTAssertEqual(DataBackup.backupOrigin(of: ["android_metadata"]), .unknown)
    }
}
