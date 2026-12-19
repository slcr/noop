import XCTest
@testable import WhoopStore

final class CoachMessageStoreTests: XCTestCase {
    private func row(_ id: String, _ role: String, _ text: String, at t: Int, order: Int, in conv: String) -> CoachMessageRow {
        CoachMessageRow(id: id, role: role, text: text, provider: "anthropic", createdAt: t, orderIndex: order,
                        conversationId: conv)
    }

    func testReplacingOneConversationKeepsTheOthers() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("a1", "user", "First", at: 100, order: 0, in: "A")],
                                             conversationId: "A")
        try await store.replaceCoachMessages([row("b1", "assistant", "Brief", at: 200, order: 0, in: "B"),
                                              row("b2", "user", "Second", at: 201, order: 1, in: "B")],
                                             conversationId: "B")
        try await store.replaceCoachMessages([row("a1", "user", "First", at: 100, order: 0, in: "A"),
                                              row("a2", "assistant", "Reply", at: 300, order: 1, in: "A")],
                                             conversationId: "A")

        let list = try await store.coachConversations()
        XCTAssertEqual(list.map(\.id), ["A", "B"])
        XCTAssertEqual(list.map(\.title), ["First", "Second"])
        XCTAssertEqual(list.map(\.messageCount), [2, 2])
        let b = try await store.coachMessages(conversationId: "B")
        XCTAssertEqual(b.map(\.text), ["Brief", "Second"])
    }

    func testTitleFallsBackToFirstReplyWithoutAQuestion() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("x", "assistant", "Today's brief", at: 1, order: 0, in: "C")],
                                             conversationId: "C")
        let list = try await store.coachConversations()
        XCTAssertEqual(list.first?.title, "Today's brief")
    }

    func testDeleteRemovesOnlyThatConversation() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("a", "user", "A", at: 1, order: 0, in: "A")], conversationId: "A")
        try await store.replaceCoachMessages([row("b", "user", "B", at: 2, order: 0, in: "B")], conversationId: "B")
        try await store.deleteCoachConversation(id: "A")
        let list = try await store.coachConversations()
        XCTAssertEqual(list.map(\.id), ["B"])
    }

    func testHistoryIsCappedToTheNewestConversations() async throws {
        let store = try await WhoopStore.inMemory()
        let n = WhoopStore.maxCoachConversations + 3
        for i in 0..<n {
            try await store.replaceCoachMessages([row("m\(i)", "user", "Q\(i)", at: i, order: 0, in: "c\(i)")],
                                                 conversationId: "c\(i)")
        }
        let list = try await store.coachConversations()
        XCTAssertEqual(list.count, WhoopStore.maxCoachConversations)
        XCTAssertEqual(list.first?.id, "c\(n - 1)")
        XCTAssertFalse(list.contains { $0.id == "c0" })
    }
}
