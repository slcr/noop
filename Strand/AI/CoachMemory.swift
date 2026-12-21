import Foundation

/// One thing the user asked the coach to remember.
struct CoachMemory: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    /// The reply that saved it, which shows it with an Undo.
    var messageId: UUID?
    var createdAt = Date()
}

/// What the coach remembers, on this device only. It goes out with each question, so the coach can use it.
@MainActor
final class CoachMemoryStore: ObservableObject {
    static let shared = CoachMemoryStore()

    @Published private(set) var memories: [CoachMemory] {
        didSet { if let data = try? JSONEncoder().encode(memories) { defaults.set(data, forKey: Self.key) } }
    }

    private static let key = "coach.memories.v1"
    /// Each one is sent with every question, so the list stays short.
    static let limit = 30
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        memories = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([CoachMemory].self, from: $0) } ?? []
    }

    /// Skips what is already remembered. The oldest makes room once the list is full.
    func add(_ text: String, messageId: UUID? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !memories.contains(where: { $0.text.caseInsensitiveCompare(text) == .orderedSame }) else { return }
        memories = (memories + [CoachMemory(text: text, messageId: messageId)]).suffix(Self.limit)
    }

    func remove(_ id: UUID) { memories.removeAll { $0.id == id } }

    /// Puts a removed one back where it was.
    func restore(_ memory: CoachMemory) {
        guard !memories.contains(where: { $0.id == memory.id }) else { return }
        memories = (memories + [memory]).sorted { $0.createdAt < $1.createdAt }
    }

    /// The block sent with a question, or nil when there is nothing to say.
    var context: String? {
        memories.isEmpty ? nil : "WHAT THE USER ASKED YOU TO REMEMBER:\n" + memories.map { "  - " + $0.text }.joined(separator: "\n")
    }
}
