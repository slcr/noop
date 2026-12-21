import Foundation

/// How a coach reply is read: what it asks the app to remember, and where one chat bubble ends.
public enum CoachReply {

    // MARK: - Memory

    static let open = "<<remember:", close = ">>"

    /// Told to the model with each question. Providers differ in tool support, so a fact travels as a line
    /// of its own, like workouts travel in a block.
    public static let memoryGuide = """
    REMEMBERING THINGS:
    Only when the user explicitly asks you to remember, note or keep in mind something lasting about them, end \
    your reply with one line per fact, exactly in this form: \(open) the fact in the reply language, under 20 words\(close)
    The app hides that line, saves the fact and shows the user what was saved. Never do this on your own initiative, \
    and never for health findings the user did not state.
    """

    /// The reply without its memory lines, and the facts in them. A line still arriving is held back too,
    /// so its markup never flashes up in the chat.
    public static func memories(in reply: String) -> (text: String, facts: [String]) {
        guard reply.contains("<<") else { return (reply, []) }
        var text = reply, facts: [String] = []
        while let start = text.range(of: open, options: .caseInsensitive) {
            guard let end = text.range(of: close, range: start.upperBound..<text.endIndex) else {
                text.removeSubrange(start.lowerBound...)
                break
            }
            let fact = text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if !fact.isEmpty { facts.append(String(fact.prefix(200))) }
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        // "<<rem" at the very end is the start of a marker, not text.
        if let tail = text.range(of: "<<", options: .backwards),
           open.lowercased().hasPrefix(text[tail.lowerBound...].lowercased()) {
            text.removeSubrange(tail.lowerBound...)
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), facts)
    }

    // MARK: - Bubbles

    /// A Markdown reply as chat bubbles: one per paragraph. A list, a table and a code block stay whole, a
    /// heading keeps what it heads, and a line ending in a colon keeps the list it introduces.
    public static func bubbles(_ markdown: String) -> [String] {
        var blocks: [[Substring]] = [], current: [Substring] = [], fenced = false
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let bare = line.trimmingCharacters(in: .whitespaces)
            if bare.hasPrefix("```") { fenced.toggle() }
            if bare.isEmpty, !fenced {
                if !current.isEmpty { blocks.append(current) }
                current = []
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { blocks.append(current) }

        var out: [[Substring]] = []
        for block in blocks {
            if let last = out.last, joins(last, block) {
                out[out.count - 1] = last + [""] + block
            } else if !isRule(block) {
                out.append(block)
            }
        }
        return out.map { $0.joined(separator: "\n") }
    }

    private static func joins(_ before: [Substring], _ next: [Substring]) -> Bool {
        guard let last = before.last, let first = next.first else { return false }
        let end = last.trimmingCharacters(in: CharacterSet(charactersIn: " *_"))
        // A lone bold line is a heading too.
        let bold = before.count == 1 && last.hasPrefix("**") && last.hasSuffix("**")
        if last.hasPrefix("#") || bold { return true }
        if isList(first) { return end.hasSuffix(":") || isListItem(last) || last.hasPrefix("  ") }
        // The indented second paragraph of a list item.
        return first.hasPrefix("  ") && (isListItem(last) || last.hasPrefix("  "))
    }

    private static func isList(_ line: Substring) -> Bool { isListItem(line) || line.hasPrefix("|") }

    private static func isListItem(_ line: Substring) -> Bool {
        let bare = line.drop { $0 == " " }
        if bare.hasPrefix("- ") || bare.hasPrefix("* ") || bare.hasPrefix("+ ") || bare.hasPrefix("• ") { return true }
        let digits = bare.prefix { $0.isNumber }
        return !digits.isEmpty && digits.count <= 3 && [". ", ") "].contains { bare.dropFirst(digits.count).hasPrefix($0) }
    }

    private static func isRule(_ block: [Substring]) -> Bool {
        block.count == 1 && ["---", "***", "___"].contains(block[0].trimmingCharacters(in: .whitespaces))
    }
}
