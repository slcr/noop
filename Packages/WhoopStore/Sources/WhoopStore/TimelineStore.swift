import Foundation
import GRDB

// Timed entries the user adds to the timeline (migration v55), and the plans they tick off. Water and
// caffeine keep their own stores: the timeline reads those in place and never copies them here.

/// One logged moment or span.
public struct TimelineEntryRow: Equatable, Codable, Sendable, Identifiable {
    public var id: String
    /// `TimelineKind.rawValue`. A kind this build does not know is shown as a free entry.
    public var kind: String
    public var name: String?
    public var count: Int
    public var milligrams: Double?
    public var startTs: Int
    public var endTs: Int?

    public init(id: String = UUID().uuidString, kind: String, name: String? = nil, count: Int = 1,
                milligrams: Double? = nil, startTs: Int, endTs: Int? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.count = count
        self.milligrams = milligrams
        self.startTs = startTs
        self.endTs = endTs
    }

    init(_ row: Row) {
        self.init(id: row["id"], kind: row["kind"], name: row["name"], count: row["count"],
                  milligrams: row["milligrams"], startTs: row["startTs"], endTs: row["endTs"])
    }
}

/// Something to do later: once on `day`, or on the weekdays of `weekdayMask` from `day` on.
public struct TimelinePlanRow: Equatable, Codable, Sendable, Identifiable {
    public var id: String
    public var kind: String
    public var name: String?
    public var count: Int
    public var milligrams: Double?
    public var millilitres: Double?
    /// Local minute of the day, so a plan stays at 21:00 through travel and clock changes.
    public var minute: Int
    public var durationMin: Int?
    /// Bit 0 = Sunday … bit 6 = Saturday, like `liftProgram.weekdayMask`. 0 = once.
    public var weekdayMask: Int
    /// yyyy-MM-dd: the day itself, or the first day of a repeat.
    public var day: String
    public var remind: Bool

    public init(id: String = UUID().uuidString, kind: String, name: String? = nil, count: Int = 1,
                milligrams: Double? = nil, millilitres: Double? = nil, minute: Int, durationMin: Int? = nil,
                weekdayMask: Int = 0, day: String, remind: Bool = false) {
        self.id = id
        self.kind = kind
        self.name = name
        self.count = count
        self.milligrams = milligrams
        self.millilitres = millilitres
        self.minute = minute
        self.durationMin = durationMin
        self.weekdayMask = weekdayMask
        self.day = day
        self.remind = remind
    }

    init(_ row: Row) {
        self.init(id: row["id"], kind: row["kind"], name: row["name"], count: row["count"],
                  milligrams: row["milligrams"], millilitres: row["millilitres"], minute: row["minute"],
                  durationMin: row["durationMin"], weekdayMask: row["weekdayMask"], day: row["day"],
                  remind: row["remind"])
    }
}

/// A plan ticked off on one day, and the entry that tick created.
public struct TimelinePlanDone: Equatable, Sendable {
    public var planId: String
    public var day: String
    /// Where the logged entry lives, e.g. `entry:<id>` or `caffeine:<uuid>`.
    public var ref: String

    public init(planId: String, day: String, ref: String) {
        self.planId = planId
        self.day = day
        self.ref = ref
    }
}

extension WhoopStore {
    static func migrateTimeline(_ db: Database) throws {
        try db.create(table: "timelineEntry") { t in
            t.column("id", .text).primaryKey()
            t.column("kind", .text).notNull()
            t.column("name", .text)
            t.column("count", .integer).notNull().defaults(to: 1)
            t.column("milligrams", .double)
            t.column("startTs", .integer).notNull()
            t.column("endTs", .integer)
        }
        try db.create(index: "idx_timelineEntry_startTs", on: "timelineEntry", columns: ["startTs"])
        try db.create(table: "timelinePlan") { t in
            t.column("id", .text).primaryKey()
            t.column("kind", .text).notNull()
            t.column("name", .text)
            t.column("count", .integer).notNull().defaults(to: 1)
            t.column("milligrams", .double)
            t.column("millilitres", .double)
            t.column("minute", .integer).notNull()
            t.column("durationMin", .integer)
            t.column("weekdayMask", .integer).notNull().defaults(to: 0)
            t.column("day", .text).notNull()
            t.column("remind", .boolean).notNull().defaults(to: false)
        }
        try db.create(table: "timelinePlanDone") { t in
            t.column("planId", .text).notNull()
            t.column("day", .text).notNull()
            t.column("ref", .text).notNull()
            t.primaryKey(["planId", "day"])
        }
    }

    // MARK: - Entries

    /// Entries that start in `[from, to)`, or started before and run into it. Oldest first.
    public nonisolated func timelineEntries(from: Int, to: Int) async throws -> [TimelineEntryRow] {
        try syncRead { db in
            // No span is longer than a day, which keeps the read on the index.
            try Row.fetchAll(db, sql: """
                SELECT * FROM timelineEntry
                WHERE startTs < ? AND startTs >= ? AND (startTs >= ? OR endTs > ?)
                ORDER BY startTs ASC, id ASC
                """, arguments: [to, from - 86_400, from, from]).map(TimelineEntryRow.init)
        }
    }

    public func upsertTimelineEntry(_ e: TimelineEntryRow) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO timelineEntry (id, kind, name, count, milligrams, startTs, endTs)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET kind = excluded.kind, name = excluded.name, count = excluded.count,
                    milligrams = excluded.milligrams, startTs = excluded.startTs, endTs = excluded.endTs
                """, arguments: [e.id, e.kind, e.name, e.count, e.milligrams, e.startTs, e.endTs])
        }
    }

    public func deleteTimelineEntry(id: String) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM timelineEntry WHERE id = ?", arguments: [id])
        }
    }

    // MARK: - Plans

    public nonisolated func timelinePlans() async throws -> [TimelinePlanRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM timelinePlan ORDER BY minute ASC, id ASC").map(TimelinePlanRow.init)
        }
    }

    public func upsertTimelinePlan(_ p: TimelinePlanRow) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO timelinePlan (id, kind, name, count, milligrams, millilitres, minute, durationMin,
                                          weekdayMask, day, remind)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET kind = excluded.kind, name = excluded.name, count = excluded.count,
                    milligrams = excluded.milligrams, millilitres = excluded.millilitres, minute = excluded.minute,
                    durationMin = excluded.durationMin, weekdayMask = excluded.weekdayMask, day = excluded.day,
                    remind = excluded.remind
                """, arguments: [p.id, p.kind, p.name, p.count, p.milligrams, p.millilitres, p.minute, p.durationMin,
                                 p.weekdayMask, p.day, p.remind])
        }
    }

    /// Deletes the plan. What was already ticked off stays logged.
    public func deleteTimelinePlan(id: String) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM timelinePlan WHERE id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM timelinePlanDone WHERE planId = ?", arguments: [id])
        }
    }

    public nonisolated func timelinePlansDone(day: String) async throws -> [TimelinePlanDone] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM timelinePlanDone WHERE day = ?", arguments: [day])
                .map { TimelinePlanDone(planId: $0["planId"], day: $0["day"], ref: $0["ref"]) }
        }
    }

    public func markTimelinePlanDone(_ done: TimelinePlanDone) async throws {
        try syncWrite { db in
            try db.execute(sql: "INSERT OR REPLACE INTO timelinePlanDone (planId, day, ref) VALUES (?, ?, ?)",
                           arguments: [done.planId, done.day, done.ref])
        }
    }

    /// Opens whatever plan the entry behind `ref` had ticked off.
    public func clearTimelinePlanDone(ref: String) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM timelinePlanDone WHERE ref = ?", arguments: [ref])
        }
    }
}
