import Foundation

/// A workout the AI Coach wrote, checked against the exercise library and the equipment at home.
///
/// The model answers in text, on every provider alike, so a workout travels as a fenced
/// `noop-workout` block holding JSON. Nothing in it is trusted: only library exercises that work with the
/// user's equipment get through, every number is clamped, and nothing is saved until the user taps Save.
public struct CoachWorkout: Equatable, Sendable {
    public struct Line: Equatable, Identifiable, Sendable {
        public let exercise: CatalogExercise
        public let sets: Int
        /// Repetitions, or seconds when the exercise is a hold.
        public let count: Int
        public let restSec: Int
        public let weightKg: Double?
        public var id: String { exercise.id }

        var seconds: Int { sets * (WorkoutPlanner.workSeconds(exercise, count: count) + restSec) }
    }

    public let name: String
    /// Bit 0 is Sunday, like `LiftProgramRow.weekdayMask`. Zero when the workout has no fixed day.
    public let weekdayMask: Int
    public let lines: [Line]
    /// What the Coach asked for that is not in the library or not possible with the equipment.
    public let leftOut: [String]
    public var minutes: Int { WorkoutPlanner.minutes(lines.reduce(0) { $0 + $1.seconds }) }

    /// A reply cut into what is shown as text and what is shown as a workout.
    public enum Part: Equatable, Sendable {
        case text(String)
        case workout(CoachWorkout)
        /// The block has started but not ended: still arriving, or cut off.
        case unfinished
        /// The block ended but holds nothing usable.
        case unreadable
    }

    static let tag = "noop-workout"
    static let days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    public static func parts(of reply: String, equipment: Set<ExerciseEquipment>) -> [Part] {
        // The usual reply has no workout in it, and this runs for every streamed chunk.
        guard reply.contains(tag) else { return [.text(reply)] }
        var out: [Part] = []
        var prose: [Substring] = [], block: [Substring]?
        func flush() {
            let text = prose.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { out.append(.text(text)) }
            prose = []
        }
        for line in reply.split(separator: "\n", omittingEmptySubsequences: false) {
            let bare = line.trimmingCharacters(in: .whitespaces)
            if let open = block {
                if bare.hasPrefix("```") {
                    out.append(decode(open.joined(separator: "\n"), equipment: equipment).map(Part.workout) ?? .unreadable)
                    block = nil
                } else {
                    block = open + [line]
                }
            } else if bare.hasPrefix("```"), bare.contains(tag) {
                flush()
                block = []
            } else {
                prose.append(line)
            }
        }
        flush()
        if block != nil { out.append(.unfinished) }
        return out
    }

    static func decode(_ json: String, equipment: Set<ExerciseEquipment>) -> CoachWorkout? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let rows = root["exercises"] as? [[String: Any]] else { return nil }
        var lines: [Line] = [], leftOut: [String] = []
        for row in rows.prefix(20) {
            guard let wanted = row["id"] as? String ?? row["name"] as? String else { continue }
            guard let exercise = ExerciseCatalog.exercise(wanted) ?? ExerciseCatalog.match(wanted),
                  exercise.isAvailable(with: equipment) else {
                leftOut.append(ExerciseCatalog.exercise(wanted)?.name.en ?? String(wanted.prefix(60)))
                continue
            }
            // A program line is found again by its exercise, so the second mention adds nothing.
            guard !lines.contains(where: { $0.id == exercise.id }) else { continue }
            let weight = number(row["kg"]).flatMap { $0 > 0 ? min($0, 300) : nil }
            lines.append(Line(exercise: exercise,
                              sets: whole(row["sets"], 1...10) ?? 3,
                              count: whole(row["count"], exercise.isTimed ? 5...14_400 : 1...100) ?? exercise.count,
                              restSec: whole(row["rest"], 0...600) ?? 60,
                              weightKg: usesWeight(exercise) ? weight : nil))
        }
        guard !lines.isEmpty else { return nil }
        let mask = (root["days"] as? [String] ?? []).reduce(0) { mask, day in
            days.firstIndex(of: String(day.lowercased().prefix(3))).map { mask | (1 << $0) } ?? mask
        }
        let name = (root["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return CoachWorkout(name: String(name.prefix(60)), weekdayMask: mask, lines: lines, leftOut: leftOut)
    }

    private static func usesWeight(_ e: CatalogExercise) -> Bool {
        !e.equipment.isDisjoint(with: [.dumbbells, .kettlebell])
    }

    private static func number(_ value: Any?) -> Double? {
        let n = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
        return n.flatMap { $0.isFinite ? $0 : nil }
    }

    private static func whole(_ value: Any?, _ range: ClosedRange<Int>) -> Int? {
        number(value).map { Int(min(max($0, Double(range.lowerBound)), Double(range.upperBound)).rounded()) }
    }

    // MARK: - What the Coach is told

    /// How to write a workout, and every exercise that fits the equipment. One line a pattern: the list
    /// goes out with each question, and local models have small windows.
    public static func guide(equipment: Set<ExerciseEquipment>) -> String {
        let library = ExercisePattern.allCases.compactMap { pattern -> String? in
            let fitting = ExerciseCatalog.all.filter { $0.pattern == pattern && $0.isAvailable(with: equipment) }
            guard !fitting.isEmpty else { return nil }
            return "  \(pattern.rawValue): " + fitting.map { e in
                "\(e.id)(\(e.count)\(e.isTimed ? "s" : "")\(e.perSide ? "/side" : ""),L\(e.level),\(e.primary.rawValue)\(usesWeight(e) ? ",kg" : ""))"
            }.joined(separator: " ")
        }
        return """
        CREATING WORKOUTS IN THE APP:
        When the user asks for a workout or training plan, or agrees to one, add one fenced block per workout. \
        The app shows it as a card the user can save to their Lift Log. This block is the only code block allowed:
        ```\(tag)
        {"name":"Upper body","days":["mon","thu"],"exercises":[{"id":"gobletSquat","sets":3,"count":10,"rest":60,"kg":12}]}
        ```
        Rules: use only ids from the list below, they all fit the user's equipment. count is repetitions, or \
        seconds for exercises marked s; rest is seconds. Leave out kg unless the logged sets show a weight to go by. \
        Leave out days unless the user wants fixed days. Write the name in the reply language. Match length and \
        difficulty to the time the user has and today's charge, and balance the week around the saved programs. \
        Do not list the exercises again in the text and never mention ids or JSON; explain the idea in a few \
        sentences. You cannot save anything yourself: the user taps Save on the card.
        Exercises as id(usual count, L = difficulty 1-3, main muscle, kg = takes a weight):
        \(library.joined(separator: "\n"))
        """
    }
}
