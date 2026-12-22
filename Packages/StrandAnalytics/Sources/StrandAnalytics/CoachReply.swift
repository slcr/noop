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

    /// Told to the model for every chat reply and brief, so an edited coach prompt keeps the chat a chat.
    public static let chatGuide = """
    HOW TO WRITE:
    This is a text chat, not a report. Write like a person texting: two to five short messages, each one or two \
    sentences, with an empty line between them. The app shows each as its own bubble. Weave numbers into the \
    sentences and pick only the few that matter. No headings, no numbered sections, no "Label: text" lines, and \
    **bold** at most once or twice in the whole reply. Use a list only for real lists such as exercises or steps, \
    with a few words per item. Use a table only when asked for a week plan. Leave details out and let the user ask, \
    and end with a short question only when there is something to decide.
    """

    /// A list item longer than this reads as a paragraph, so its list becomes one bubble an item.
    static let shortItem = 70

    /// A Markdown reply as chat bubbles: one per paragraph. A list of short items, a table and a code block stay
    /// whole, a heading keeps what it heads, and a line ending in a colon keeps the list it introduces.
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
        return out.flatMap(splitLongList).map { $0.joined(separator: "\n") }
    }

    /// A list of whole paragraphs, cut into what comes before it and one bubble an item. Bullets go; numbers stay.
    private static func splitLongList(_ block: [Substring]) -> [[Substring]] {
        guard !block.contains(where: { $0.hasPrefix("|") || $0.drop { $0 == " " }.hasPrefix("```") }) else { return [block] }
        var pieces: [[Substring]] = [[]]
        for line in block {
            if !line.hasPrefix(" "), isListItem(line) { pieces.append([line]) } else { pieces[pieces.count - 1].append(line) }
        }
        guard pieces.dropFirst().contains(where: { $0[0].count > shortItem }) else { return [block] }
        var items = pieces.dropFirst().map { item -> [Substring] in
            item[0].first?.isNumber == true ? item : [item[0].dropFirst(2)] + item.dropFirst()
        }
        var lead = pieces[0]
        while lead.last?.isEmpty == true { lead.removeLast() }
        if lead.count == 1, isHeading(lead[0]) {
            items[0] = lead + [""] + items[0]
        } else if !lead.isEmpty {
            items.insert(lead, at: 0)
        }
        return items.map { item in Array(item.prefix((item.lastIndex { !$0.isEmpty } ?? 0) + 1)) }
    }

    private static func isHeading(_ line: Substring) -> Bool {
        // A lone bold line is a heading too.
        line.hasPrefix("#") || (line.hasPrefix("**") && line.hasSuffix("**"))
    }

    private static func joins(_ before: [Substring], _ next: [Substring]) -> Bool {
        guard let last = before.last, let first = next.first else { return false }
        let end = last.trimmingCharacters(in: CharacterSet(charactersIn: " *_"))
        if last.hasPrefix("#") || (before.count == 1 && isHeading(last)) { return true }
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
