import Foundation
import GRDB

// MARK: - v39 store: persisted Coach conversations (PRD-K2, history in v51)
//
// CoachMessageStore.swift — GRDB CRUD over the `coachMessage` table (migration v39), so the AI
// Coach's chat survives relaunch. Mirrors the established `LabMarkerStore` idiom: a plain Codable
// row struct, raw `Row` fetch + manual decode, all GRDB work via the actor's `syncWrite`/`syncRead`.
//
// Stores the coach's text replies, the user's questions and, since v56, the summary text that went out
// with a question. No raw biometric readings are in any of them, so this carries the same no-raw-egress
// posture as the network call itself. NOT part of the `.noopbak` backup whitelist.

/// One persisted turn in a Coach conversation.
public struct CoachMessageRow: Equatable, Codable, Sendable {
    public var id: String
    public var role: String          // "user" | "assistant"
    public var text: String
    public var provider: String
    public var createdAt: Int        // epoch seconds
    public var orderIndex: Int       // monotonic replay order (two streamed turns can share createdAt)
    public var conversationId: String
    /// For a reply: the data summary sent with its question, word for word (v56).
    public var context: String?

    public init(id: String, role: String, text: String, provider: String, createdAt: Int, orderIndex: Int,
                conversationId: String = "legacy", context: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.provider = provider
        self.createdAt = createdAt
        self.orderIndex = orderIndex
        self.conversationId = conversationId
        self.context = context
    }

    static func decode(_ row: Row) -> CoachMessageRow {
        CoachMessageRow(
            id: row["id"], role: row["role"], text: row["text"], provider: row["provider"],
            createdAt: row["createdAt"], orderIndex: row["orderIndex"], conversationId: row["conversationId"],
            context: row["context"]
        )
    }
}

/// One stored Coach conversation as the history list shows it (v51).
public struct CoachConversationSummary: Equatable, Sendable, Identifiable {
    public var id: String
    /// The first question asked, or the first reply when the conversation opened with a brief.
    public var title: String
    /// The newest turn's time, epoch seconds.
    public var updatedAt: Int
    public var messageCount: Int

    public init(id: String, title: String, updatedAt: Int, messageCount: Int) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
        self.messageCount = messageCount
    }
}

extension WhoopStore {

    /// How many conversations the history keeps. The oldest beyond it are dropped when a newer one is
    /// saved, so the table stays bounded (each conversation is itself capped by the caller).
    public static let maxCoachConversations = 100

    /// Every stored turn of every conversation, oldest first (by `orderIndex`).
    public nonisolated func coachMessages() async throws -> [CoachMessageRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM coachMessage ORDER BY orderIndex ASC")
                .map(CoachMessageRow.decode)
        }
    }

    /// One conversation's turns, oldest first.
    public nonisolated func coachMessages(conversationId: String) async throws -> [CoachMessageRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM coachMessage WHERE conversationId = ? ORDER BY orderIndex ASC
                """, arguments: [conversationId])
                .map(CoachMessageRow.decode)
        }
    }

    /// The stored conversations, newest first.
    public nonisolated func coachConversations() async throws -> [CoachConversationSummary] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT c.conversationId AS id, MAX(c.createdAt) AS updatedAt, COUNT(*) AS n,
                  COALESCE(
                    (SELECT text FROM coachMessage u WHERE u.conversationId = c.conversationId
                       AND u.role = 'user' AND u.text <> '' ORDER BY u.orderIndex LIMIT 1),
                    (SELECT text FROM coachMessage a WHERE a.conversationId = c.conversationId
                       AND a.text <> '' ORDER BY a.orderIndex LIMIT 1),
                    '') AS title
                FROM coachMessage c
                GROUP BY c.conversationId
                ORDER BY updatedAt DESC
                """)
                .map { row in
                    CoachConversationSummary(id: row["id"], title: row["title"],
                                             updatedAt: row["updatedAt"], messageCount: row["n"])
                }
        }
    }

    /// Replace one conversation's stored turns with `rows` in one transaction, leaving every other
    /// conversation alone. Simpler and safer than incremental insert/update/delete bookkeeping across
    /// the engine's several streaming-finalization call sites; a conversation is capped at the caller's
    /// `maxStoredMessages`, so a full replace is always cheap. Called once per completed send/brief.
    /// Drops the oldest conversations beyond `maxCoachConversations`.
    public func replaceCoachMessages(_ rows: [CoachMessageRow], conversationId: String) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage WHERE conversationId = ?", arguments: [conversationId])
            for row in rows {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO coachMessage
                      (id, role, text, provider, createdAt, orderIndex, conversationId, context)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [row.id, row.role, row.text, row.provider, row.createdAt,
                                     row.orderIndex, conversationId, row.context])
            }
            try db.execute(sql: """
                DELETE FROM coachMessage WHERE conversationId IN (
                  SELECT conversationId FROM coachMessage GROUP BY conversationId
                  ORDER BY MAX(createdAt) DESC LIMIT -1 OFFSET ?)
                """, arguments: [Self.maxCoachConversations])
        }
    }

    /// Delete one conversation from the history.
    public func deleteCoachConversation(id: String) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage WHERE conversationId = ?", arguments: [id])
        }
    }

    /// Wipe every stored conversation.
    public func clearCoachMessages() async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage")
        }
    }
}
