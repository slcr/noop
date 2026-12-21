import XCTest
import GRDB
@testable import WhoopStore

final class TimelineStoreTests: XCTestCase {
    /// v55 only adds tables: a database written at v54 keeps its rows and gains three empty ones.
    func testV55AddsTablesAndKeepsExistingRows() async throws {
        let queue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(queue, upTo: "v54-workout-plan")
        try await queue.write { db in
            try db.execute(sql: "INSERT INTO journal (deviceId, day, question, answeredYes) VALUES ('noop-journal', '2026-12-20', 'Q', 1)")
        }
        try WhoopStore.makeMigrator().migrate(queue)
        try await queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journal"), 1)
            for table in ["timelineEntry", "timelinePlan", "timelinePlanDone"] {
                XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)"), 0, table)
            }
        }
    }

    func testEntriesRoundTripAndReachIntoTheNextDay() async throws {
        let store = try await WhoopStore.inMemory()
        let day = 1_000_000
        let sauna = TimelineEntryRow(id: "a", kind: "sauna", startTs: day + 100, endTs: day + 1900)
        let late = TimelineEntryRow(id: "b", kind: "reading", startTs: day - 600, endTs: day + 600)
        let before = TimelineEntryRow(id: "c", kind: "meal", name: "Dinner", startTs: day - 900)
        let pills = TimelineEntryRow(id: "d", kind: "supplement", name: "Magnesium", count: 2, milligrams: 400, startTs: day + 50)
        for e in [sauna, late, before, pills] { try await store.upsertTimelineEntry(e) }
        let read = try await store.timelineEntries(from: day, to: day + 86_400)
        XCTAssertEqual(read, [late, pills, sauna])
        var moved = sauna
        moved.startTs = day + 200
        try await store.upsertTimelineEntry(moved)
        try await store.deleteTimelineEntry(id: "b")
        let after = try await store.timelineEntries(from: day, to: day + 86_400)
        XCTAssertEqual(after, [pills, moved])
    }

    func testPlansAndTicks() async throws {
        let store = try await WhoopStore.inMemory()
        let plan = TimelinePlanRow(id: "p", kind: "supplement", name: "Magnesium", milligrams: 400, minute: 21 * 60,
                                   weekdayMask: 0b0111110, day: "2026-12-21", remind: true)
        try await store.upsertTimelinePlan(plan)
        let plans = try await store.timelinePlans()
        XCTAssertEqual(plans, [plan])
        let done = TimelinePlanDone(planId: "p", day: "2026-12-21", ref: "entry:x")
        try await store.markTimelinePlanDone(done)
        try await store.markTimelinePlanDone(done)
        var ticks = try await store.timelinePlansDone(day: "2026-12-21")
        XCTAssertEqual(ticks, [done])
        try await store.clearTimelinePlanDone(ref: "entry:x")
        ticks = try await store.timelinePlansDone(day: "2026-12-21")
        XCTAssertTrue(ticks.isEmpty)
        try await store.markTimelinePlanDone(done)
        try await store.deleteTimelinePlan(id: "p")
        ticks = try await store.timelinePlansDone(day: "2026-12-21")
        XCTAssertTrue(ticks.isEmpty)
    }
}
