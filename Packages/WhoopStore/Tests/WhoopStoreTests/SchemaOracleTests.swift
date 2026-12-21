import XCTest
import GRDB
@testable import WhoopStore

/// GRDB SCHEMA ORACLE — a schema drift guard (#775).
///
/// `Resources/schema_oracle.json` pins, for every table, the columns **in order** with their SQLite
/// type affinity / NOT NULL / DEFAULT, the primary-key composition, and the explicit indices. The
/// tests run the real GRDB migrator into an in-memory database and compare `PRAGMA table_info` /
/// `index_list` against it, so no migration changes the resulting schema without the fixture saying so.
final class SchemaOracleTests: XCTestCase {

    // MARK: - Fixture

    struct Oracle: Decodable {
        let grdbMigrations: [String]
        let tables: [String: OracleTable]
    }
    struct OracleTable: Decodable {
        let columns: [OracleColumn]
        let primaryKey: [String]
        let indices: [OracleIndex]
    }
    struct OracleColumn: Decodable {
        let name: String
        let affinity: String
        let notNull: Bool
        let `default`: String?
    }
    struct OracleIndex: Decodable {
        let name: String
        let unique: Bool
        let columns: [String]
    }
    private func loadOracle() throws -> Oracle {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "schema_oracle", withExtension: "json"),
                                "missing schema_oracle.json test resource")
        return try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: url))
    }

    // MARK: - Live GRDB schema

    /// SQLite type affinity from a declared column type (datatype3 §3.1). GRDB writes DOUBLE where Room
    /// writes REAL — both REAL affinity, so the rule collapses a spelling difference that is not drift,
    /// while keeping BOOLEAN (NUMERIC) distinct from INTEGER, which genuinely is.
    static func sqliteAffinity(of declaredType: String) -> String {
        let t = declaredType.uppercased()
        if t.contains("INT") { return "INTEGER" }
        if t.contains("CHAR") || t.contains("CLOB") || t.contains("TEXT") { return "TEXT" }
        if t.contains("BLOB") || t.isEmpty { return "BLOB" }
        if t.contains("REAL") || t.contains("FLOA") || t.contains("DOUB") { return "REAL" }
        return "NUMERIC"
    }

    private func expectedColumns(_ table: OracleTable) -> [LiveColumn] {
        table.columns.map { LiveColumn(name: $0.name, affinity: $0.affinity, notNull: $0.notNull, default: $0.default) }
    }

    // MARK: - Tests

    /// Every GRDB table matches the oracle: column names **in order**, affinity, NOT NULL, DEFAULT,
    /// primary-key composition, and explicit indices.
    ///
    /// Reports EVERY mismatch rather than stopping at the first: a schema that has drifted has usually
    /// drifted in more than one place, and a guardrail that surfaces one column per run turns a single
    /// review into several.
    func testGrdbSchemaMatchesOracle() async throws {
        let oracle = try loadOracle()
        let live = try await WhoopStore.inMemory().liveSchemaForTest()
        var problems: [String] = []

        for (name, table) in oracle.tables.sorted(by: { $0.key < $1.key }) {
            guard let actual = live[name] else {
                problems.append("\(name): pinned by schema_oracle.json but the GRDB migrator never creates it")
                continue
            }
            let expected = expectedColumns(table)
            if actual.columns.map(\.name) != expected.map(\.name) {
                problems.append("\(name): GRDB column ORDER/SET differs from schema_oracle.json\n"
                                + "      oracle: \(expected.map(\.name))\n"
                                + "      grdb:   \(actual.columns.map(\.name))")
            }
            for (want, got) in zip(expected, actual.columns) where want.name == got.name {
                if got.affinity != want.affinity {
                    problems.append("\(name).\(want.name): type affinity — oracle \(want.affinity), grdb \(got.affinity)")
                }
                if got.notNull != want.notNull {
                    problems.append("\(name).\(want.name): NOT NULL — oracle \(want.notNull), grdb \(got.notNull)")
                }
                if got.default != want.default {
                    problems.append("\(name).\(want.name): DEFAULT — oracle \(want.default ?? "none"), "
                                    + "grdb \(got.default ?? "none")")
                }
            }
            if actual.primaryKey != table.primaryKey {
                problems.append("\(name): PRIMARY KEY — oracle \(table.primaryKey), grdb \(actual.primaryKey)")
            }
            if actual.indices.map({ $0.name }) != table.indices.map({ $0.name }) {
                problems.append("\(name): index names — oracle \(table.indices.map { $0.name }), "
                                + "grdb \(actual.indices.map { $0.name })")
            }
            for want in table.indices {
                guard let got = actual.indices.first(where: { $0.name == want.name }) else { continue }
                if got.unique != want.unique {
                    problems.append("\(name).\(want.name): UNIQUE — oracle \(want.unique), grdb \(got.unique)")
                }
                if got.columns != want.columns {
                    problems.append("\(name).\(want.name): indexed columns — oracle \(want.columns), grdb \(got.columns)")
                }
            }
        }
        XCTAssertTrue(problems.isEmpty,
                      "GRDB schema drifted from schema_oracle.json (\(problems.count)):\n  - "
                      + problems.joined(separator: "\n  - "))
    }

    /// The oracle cannot quietly stop covering a table: every table the migrator creates must be pinned.
    /// This is what fails when a new migration adds a table and the fixture is not updated.
    func testOracleCoversEveryGrdbTable() async throws {
        let oracle = try loadOracle()
        let live = try await WhoopStore.inMemory().liveSchemaForTest()
        let unpinned = Set(live.keys).subtracting(oracle.tables.keys).sorted()
        XCTAssertTrue(unpinned.isEmpty,
                      "GRDB tables missing from schema_oracle.json: \(unpinned). Pin its "
                      + "columns there before the migration lands.")
    }

    /// The registered migration identifiers are pinned, so a new GRDB migration cannot land without the
    /// author opening this fixture.
    func testGrdbMigrationIdentifiersMatchOracle() throws {
        let oracle = try loadOracle()
        XCTAssertEqual(WhoopStore.makeMigrator().migrations, oracle.grdbMigrations,
                       "registered GRDB migrations differ from schema_oracle.json")
    }

    /// GRDB keys migrations by NAME and applies them in registration order; Room keys by integer
    /// version. Two migrations that both claim `vN` (PRs #369 and #475 each proposed a `v31`) are
    /// DISTINCT identifiers to GRDB, so both run happily and the vN <-> Room-version mapping silently
    /// becomes ambiguous. Worse, an exactly-duplicated identifier makes GRDB skip the second body
    /// entirely, because the first already recorded that name in `grdb_migrations`.
    ///
    /// Major versions must remain exactly 1...N. Pin the v52 compatibility
    /// repair separately so it cannot move after the first reader in v53.
    func testGrdbMigrationIdentifiersAreUniqueAndSequential() throws {
        let ids = WhoopStore.makeMigrator().migrations
        XCTAssertEqual(Set(ids).count, ids.count,
                       "duplicate GRDB migration identifier — GRDB would silently SKIP the second body")

        let repair = "v52.1-repair-ride-default"
        let v52 = try XCTUnwrap(ids.firstIndex(of: "v52-ride-discipline"))
        XCTAssertEqual(Array(ids.dropFirst(v52 + 1).prefix(2)), [repair, "v53-existing-cycling-as-gravel"])

        var numbers: [Int] = []
        let majorIDs = ids.filter { $0 != repair }
        for id in majorIDs {
            let digits = id.dropFirst().prefix { $0.isNumber }
            guard id.hasPrefix("v"), let n = Int(digits) else {
                return XCTFail("migration identifier '\(id)' is not of the form v<N>[-slug]")
            }
            numbers.append(n)
        }
        for (offset, n) in numbers.enumerated() where n != offset + 1 {
            return XCTFail("GRDB migration '\(majorIDs[offset])' claims v\(n) but is #\(offset + 1) in "
                           + "registration order — two migrations claiming the same vN, or a gap, makes the "
                           + "GRDB-name <-> Room-version mapping ambiguous. Renumber before merging.")
        }
    }

}

/// One column as `PRAGMA table_info` reports it, normalised to SQLite's type **affinity** so the
/// comparison is about how the value is stored, not how the DDL happened to spell the type.
struct LiveColumn: Equatable {
    let name: String, affinity: String, notNull: Bool, `default`: String?
}
struct LiveIndex: Equatable {
    let name: String, unique: Bool, columns: [String]
}
struct LiveTable {
    let columns: [LiveColumn], primaryKey: [String], indices: [LiveIndex]
}

extension WhoopStore {
    /// The real, migrated schema straight out of `PRAGMA table_info` / `index_list`. On the actor so it
    /// can use the internal synchronous GRDB helper; test-only, hence no shipping-code change.
    func liveSchemaForTest() throws -> [String: LiveTable] {
        try syncRead { db in
            let names = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
            var out: [String: LiveTable] = [:]
            for table in names where !table.hasPrefix("sqlite_") && !table.hasPrefix("grdb_") {
                let columns = try db.columns(in: table).map {
                    LiveColumn(name: $0.name,
                               affinity: SchemaOracleTests.sqliteAffinity(of: $0.type),
                               notNull: $0.isNotNull,
                               default: $0.defaultValueSQL)
                }
                // SQLite's implicit PK/UNIQUE indexes are an artefact of the PRIMARY KEY declaration
                // (compared directly by the oracle).
                let indices = try db.indexes(on: table)
                    .filter { !$0.name.hasPrefix("sqlite_autoindex_") }
                    .map { LiveIndex(name: $0.name, unique: $0.isUnique, columns: $0.columns) }
                    .sorted { $0.name < $1.name }
                out[table] = LiveTable(columns: columns,
                                       primaryKey: try db.primaryKey(table).columns,
                                       indices: indices)
            }
            return out
        }
    }
}
