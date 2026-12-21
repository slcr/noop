import Foundation

/// What a timeline entry is about. `rawValue` is stored and must never change.
public enum TimelineKind: String, CaseIterable, Codable, Sendable {
    case water, coffee, tea, meal, supplement, medication, alcohol
    case sauna, coldPlunge, stretching, meditation, reading, massage, walk
    case other
}

/// Reads a typed line such as "2 coffees at 8" or "sauna 7–7:30" into an entry. Fixed rules, no model.
///
/// Words are understood in English and German, and the common nouns in the app's other languages too.
/// Anything else is kept as the name of a free entry, so nothing typed is ever lost.
public enum TimelineEntryParser {
    public struct Parsed: Equatable, Sendable {
        public var kind: TimelineKind
        /// What was typed, without its time and amount. Only for kinds that need a name.
        public var name: String?
        public var count: Int
        public var millilitres: Double?
        public var milligrams: Double?
        public var start: Date
        public var end: Date?
    }

    /// - Parameters:
    ///   - day: the day being logged. Times land on it; a line without one is at `now`'s time of day.
    ///   - uses24Hour: in a 24-hour region "7" is 07:00. Otherwise it is the latest 7 o'clock already past.
    public static func parse(_ text: String, day: Date, now: Date, uses24Hour: Bool,
                             calendar: Calendar = .current) -> Parsed? {
        var line = Line(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !line.text.isEmpty else { return nil }

        var day = calendar.startOfDay(for: day)
        if let shift = line.dayShift(), let moved = calendar.date(byAdding: .day, value: shift, to: day) { day = moved }
        let nowMinute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let ago = line.ago()
        let span = ago == nil ? line.span() : nil
        let single = ago == nil && span == nil ? line.time() : nil
        let duration = line.duration()
        let volume = line.volume()
        let dose = line.dose()
        let count = line.count()

        // A clock time on today's page that has not come yet is only read as past in a 12-hour region.
        let limit = calendar.isDate(day, inSameDayAs: now) ? nowMinute : 24 * 60 - 1
        func minute(_ t: Clock) -> Int { t.minute(uses24Hour: uses24Hour, limit: limit) }
        func date(_ minute: Int) -> Date {
            // Through the calendar, so an hour lost or gained overnight does not move the entry.
            calendar.date(bySettingHour: (minute / 60) % 24, minute: minute % 60, second: 0,
                          of: calendar.date(byAdding: .day, value: minute / (24 * 60), to: day) ?? day) ?? day
        }

        var start = date(nowMinute), end: Date?
        if let ago {
            start = date(nowMinute).addingTimeInterval(-Double(ago) * 60)
        } else if let (from, to) = span {
            // "7–7:30 pm": the half that was said counts for both.
            var from = from, to = to
            if from.half == nil { from.half = to.half } else if to.half == nil { to.half = from.half }
            let a = minute(from)
            // The end is the first matching clock time after the start.
            let step = uses24Hour || to.half != nil || to.hour > 12 ? 24 * 60 : 12 * 60
            var b = to.minute(uses24Hour: true, limit: limit)
            while b <= a { b += step }
            start = date(a)
            end = date(b)
        } else if let single {
            start = date(minute(single))
        }
        if let duration, end == nil {
            if single == nil, ago == nil {
                end = start
                start = start.addingTimeInterval(-Double(duration) * 60)
            } else {
                end = start.addingTimeInterval(Double(duration) * 60)
            }
        }

        let (kind, rest) = line.kind()
        let name = rest.isEmpty ? nil : rest
        guard kind != .other || name != nil else { return nil }
        return Parsed(kind: kind, name: name, count: count ?? 1, millilitres: volume, milligrams: dose,
                      start: start, end: end)
    }

    // MARK: - Clock times

    struct Clock: Equatable {
        enum Half { case am, pm }
        var hour: Int
        var minute: Int
        var half: Half?

        func minute(uses24Hour: Bool, limit: Int) -> Int {
            switch half {
            case .am: return (hour % 12) * 60 + minute
            case .pm: return (hour % 12 + 12) * 60 + minute
            case nil:
                let said = hour * 60 + minute
                guard !uses24Hour, hour >= 1, hour <= 12 else { return said }
                let morning = (hour % 12) * 60 + minute
                return morning + 12 * 60 <= limit ? morning + 12 * 60 : morning
            }
        }
    }

    // MARK: - The line, eaten piece by piece

    struct Line {
        var text: String

        init(_ text: String) { self.text = text }

        /// The first match's groups, removing it from the line.
        private mutating func take(_ pattern: String) -> [String?]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range, in: text) else { return nil }
            let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            text.replaceSubrange(range, with: " ")
            return groups
        }

        mutating func dayShift() -> Int? {
            if take(#"\b(yesterday|gestern|ayer|hier|ieri|ontem|wczoraj|вчера)\b"#) != nil { return -1 }
            if take(#"\b(tomorrow|morgen|mañana|demain|domani|amanhã|jutro|завтра)\b"#) != nil { return 1 }
            return nil
        }

        private static let unit = #"(h|hrs?|hours?|std\.?|stunden?|m|mins?|minutes?|minuten?)"#
        private static let number = #"(\d+(?:[.,]\d+)?|an?|one|eine[rmn]?|half an?|(?:einer )?halben?)"#

        /// Minutes back from now: "20 min ago", "vor einer Stunde".
        mutating func ago() -> Int? {
            if let g = take("\\b\(Self.number)\\s*\(Self.unit)\\s+ago\\b") { return Self.minutes(g[1], g[2]) }
            if let g = take("\\bvor\\s+\(Self.number)\\s*\(Self.unit)(?![\\p{L}])") { return Self.minutes(g[1], g[2]) }
            return nil
        }

        /// "for 30 min", "20 Minuten", "1.5 h".
        mutating func duration() -> Int? {
            guard let g = take("\\b(?:for\\s+|für\\s+)?\(Self.number)\\s*\(Self.unit)(?![\\p{L}])") else { return nil }
            return Self.minutes(g[1], g[2])
        }

        private static func minutes(_ number: String?, _ unit: String?) -> Int? {
            guard let number = number?.lowercased(), let unit = unit?.lowercased() else { return nil }
            let value = Double(number.replacingOccurrences(of: ",", with: "."))
                ?? (number.hasPrefix("half") || number.contains("halbe") ? 0.5 : 1)
            let minutes = unit.hasPrefix("h") || unit.hasPrefix("st") ? value * 60 : value
            return minutes >= 1 && minutes <= 24 * 60 ? Int(minutes.rounded()) : nil
        }

        private static let clock = #"(\d{1,2})(?:[:.h](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.|uhr)?"#

        /// "7–7:30", "19:00 to 19:30", "von 19 bis 20 Uhr".
        mutating func span() -> (Clock, Clock)? {
            let pattern = "(?:\\b(?:from|von|at|um)\\s+)?(?<![\\d.,:])\(Self.clock)\\s*(?:-|–|—|\\bto\\b|\\bbis\\b|\\buntil\\b)\\s*\(Self.clock)(?![\\p{L}\\d])"
            let before = text
            guard let g = take(pattern) else { return nil }
            guard let a = Self.clock(g[1], g[2], g[3]), let b = Self.clock(g[4], g[5], g[6]) else {
                text = before
                return nil
            }
            return (a, b)
        }

        /// One clock time. A bare number only counts after "at", "um" or "@": "2 coffees" is an amount.
        mutating func time() -> Clock? {
            for pattern in ["(?:\\bat\\b|\\bum\\b|\\bgegen\\b|\\baround\\b|\\bab\\b|\\bà\\b|\\ba las\\b|\\balle\\b|@)\\s*\(Self.clock)(?![\\p{L}\\d])",
                            #"\b(\d{1,2})[:](\d{2})\s*(am|pm|a\.m\.|p\.m\.|uhr)?(?![\p{L}\d])"#,
                            #"\b(\d{1,2})()\s*(am|pm|a\.m\.|p\.m\.|uhr)(?![\p{L}\d])"#] {
                let before = text
                guard let g = take(pattern) else { continue }
                if let clock = Self.clock(g[1], g[2], g[3]) { return clock }
                text = before
            }
            return nil
        }

        private static func clock(_ hour: String?, _ minute: String?, _ half: String?) -> Clock? {
            guard let h = hour.flatMap({ Int($0) }) else { return nil }
            let m = minute.flatMap { Int($0) } ?? 0
            guard (0...24).contains(h), (0...59).contains(m) else { return nil }
            let half: Clock.Half? = switch half?.lowercased().first {
            case "a": .am
            case "p": .pm
            default: nil
            }
            guard half == nil || (1...12).contains(h) else { return nil }
            return Clock(hour: h % 24, minute: m, half: half)
        }

        /// Millilitres: "500 ml", "0,5 l", "16 oz".
        mutating func volume() -> Double? {
            guard let g = take(#"\b(\d+(?:[.,]\d+)?)\s*(ml|cl|dl|l|liters?|litres?|liter|oz)\b"#),
                  let number = g[1].flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }),
                  let unit = g[2]?.lowercased() else { return nil }
            let factor: Double = switch unit {
            case "ml": 1
            case "cl": 10
            case "dl": 100
            case "oz": 29.5735
            default: 1000
            }
            let ml = number * factor
            return ml > 0 && ml <= 5000 ? ml : nil
        }

        mutating func dose() -> Double? {
            guard let g = take(#"\b(\d+(?:[.,]\d+)?)\s*mg\b"#),
                  let mg = g[1].flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }), mg > 0 else { return nil }
            return mg
        }

        private static let words = ["a": 1, "an": 1, "one": 1, "ein": 1, "eine": 1, "einen": 1, "two": 2, "zwei": 2,
                                    "three": 3, "drei": 3, "four": 4, "vier": 4]

        /// How many, at the start of what is left: "2 coffees", "zwei Kaffee", "3x water".
        mutating func count() -> Int? {
            if let g = take(#"^\s*(\d{1,2})\s*[x×]?(?=\s)"#), let n = g[1].flatMap({ Int($0) }) {
                return min(10, max(1, n))
            }
            let first = text.split(separator: " ").first.map { $0.lowercased() } ?? ""
            guard let n = Self.words[first], take(#"^\s*\S+(?=\s)"#) != nil else { return nil }
            return n
        }

        private static let vocabulary: [(TimelineKind, [String])] = [
            (.water, ["water", "waters", "wasser", "agua", "eau", "acqua", "água", "woda", "вода", "水"]),
            (.coffee, ["coffee", "coffees", "espresso", "espressi", "cappuccino", "latte", "macchiato", "kaffee", "kaffees",
                       "café", "cafe", "cafés", "caffè", "kawa", "кофе", "咖啡"]),
            (.tea, ["tea", "teas", "tee", "matcha", "té", "thé", "tè", "chá", "herbata", "чай", "茶"]),
            (.alcohol, ["beer", "beers", "wine", "drink", "drinks", "alcohol", "cocktail", "bier", "biere", "wein", "alkohol",
                        "cerveza", "vino", "bière", "vin", "birra", "cerveja", "vinho", "piwo", "wino", "пиво", "вино"]),
            (.meal, ["breakfast", "lunch", "dinner", "meal", "snack", "brunch", "frühstück", "mittagessen", "abendessen",
                     "essen", "mahlzeit", "desayuno", "almuerzo", "cena", "repas", "déjeuner", "dîner", "pranzo",
                     "colazione", "almoço", "jantar", "śniadanie", "obiad", "kolacja", "завтрак", "обед", "ужин"]),
            (.supplement, ["supplement", "supplements", "magnesium", "creatine", "kreatin", "vitamin", "vitamins", "vitamine",
                           "omega", "zinc", "zink", "iron", "eisen", "protein", "ashwagandha", "melatonin", "suplemento",
                           "магний", "витамин"]),
            (.medication, ["medication", "medicine", "pill", "ibuprofen", "aspirin", "tablette", "tabletten", "medikament"]),
            (.sauna, ["sauna", "сауна", "桑拿"]),
            (.coldPlunge, ["plunge", "ice bath", "cold shower", "eisbad", "kaltdusche", "kalt geduscht"]),
            (.stretching, ["stretching", "stretch", "mobility", "dehnen", "estiramientos", "étirements"]),
            (.meditation, ["meditation", "meditate", "meditated", "meditieren", "meditiert", "meditación", "méditation"]),
            (.reading, ["reading", "read", "book", "lesen", "gelesen", "buch", "leer", "lecture"]),
            (.massage, ["massage", "masaje", "massaggio"]),
            (.walk, ["walk", "walking", "spaziergang", "spazieren", "paseo", "promenade", "passeggiata", "spacer"]),
        ]
        /// Little words that say nothing once the time and amount are gone.
        private static let filler: Set<String> = ["at", "um", "of", "the", "a", "an", "for", "with", "had", "took", "cup", "cups",
                                                  "glass", "glasses", "tasse", "tassen", "glas", "gläser", "getrunken", "cold",
                                                  "ein", "eine", "einen", "von", "bis", "für", "und", "and", "some", "x"]
        /// Kinds whose own name says it all; the others keep what was typed.
        private static let selfNamed: Set<TimelineKind> = [.water, .sauna, .coldPlunge, .stretching, .meditation, .reading,
                                                           .massage, .walk]

        /// The kind, and what is worth keeping as a name.
        func kind() -> (TimelineKind, String) {
            let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-–"))
            let lower = clean.lowercased()
            let tokens = Set(lower.split { !($0.isLetter || $0.isNumber) }.map(String.init))
            // The longest matching word decides, so "ice bath" beats a shorter word inside the line.
            let hit = Self.vocabulary.flatMap { kind, words in words.map { (kind, $0) } }
                .filter { _, word in
                    word.contains(" ") || word.unicodeScalars.contains { $0.value > 0x2E7F } ? lower.contains(word)
                        : tokens.contains(word)
                }
                .max { $0.1.count < $1.1.count }
            guard let (kind, word) = hit else { return (.other, clean) }
            guard !Self.selfNamed.contains(kind) else { return (kind, "") }
            let kept = clean.split(separator: " ").filter { !Self.filler.contains($0.lowercased()) }.joined(separator: " ")
            // "coffee" alone needs no name beside its kind; "oat latte" and "magnesium" do.
            let generic = [kind.rawValue, "kaffee", "kaffees", "coffees", "tee", "meal", "essen", "mahlzeit", "supplements",
                           "medikament", "alkohol", "drink", "drinks"]
            return (kind, kept.lowercased() == word && generic.contains(word) ? "" : kept)
        }
    }
}
