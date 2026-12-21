import Foundation
import WhoopStore

/// Builds a weekly workout plan from the equipment at home, the time per session and the days available.
///
/// Deterministic: the same request always gives the same plan, so a preview is exactly what gets saved.
/// It balances movement patterns (squat, hinge, push, pull, core …) and fills the requested time. It is a
/// starting point the user edits, not a prescription, and sets no weights: the first session does that.
public enum WorkoutPlanner {

    public enum Focus: String, CaseIterable, Sendable { case muscle, strength, mobility }

    public struct Request: Equatable, Sendable {
        public var equipment: Set<ExerciseEquipment>
        public var minutes: Int
        /// `Calendar` weekdays, 1 = Sunday … 7 = Saturday.
        public var weekdays: Set<Int>
        public var focus: Focus
        /// 1…3; an exercise above it is never picked.
        public var level: Int

        public init(equipment: Set<ExerciseEquipment>, minutes: Int, weekdays: Set<Int>,
                    focus: Focus, level: Int) {
            self.equipment = equipment
            self.minutes = minutes
            self.weekdays = weekdays
            self.focus = focus
            self.level = level
        }
    }

    public enum Kind: String, Sendable { case fullBody, upperBody, lowerBody, mobility }

    public struct Line: Equatable, Identifiable, Sendable {
        public let exercise: CatalogExercise
        public var sets: Int
        public var count: Int
        public var restSec: Int
        public var id: String { exercise.id }

        /// Estimated seconds including rests: about 3.5 s a repetition, both sides counted.
        public var seconds: Int { sets * (WorkoutPlanner.workSeconds(exercise, count: count) + restSec) }
    }

    public struct Session: Equatable, Identifiable, Sendable {
        public let kind: Kind
        /// 0-based among the sessions of the same kind; the app writes it as A, B, C.
        public let variant: Int
        public var weekdays: Set<Int>
        public var lines: [Line]
        public var id: String { "\(kind.rawValue)-\(variant)" }
        public var minutes: Int { WorkoutPlanner.minutes(lines.reduce(0) { $0 + $1.seconds }) }

        /// The stored form: bit 0 is Sunday (`LiftProgramRow.weekdayMask`).
        public var weekdayMask: Int { weekdays.reduce(0) { $0 | (1 << ($1 - 1)) } }
    }

    static let secondsPerRep = 3.5

    static func workSeconds(_ e: CatalogExercise, count: Int) -> Int {
        let one = e.isTimed ? Double(count) : Double(count) * secondsPerRep
        return Int((e.perSide ? one * 2 : one).rounded())
    }

    static func minutes(_ seconds: Int) -> Int { max(1, Int((Double(seconds) / 60).rounded())) }

    /// Minutes a stored program will take, on the same assumptions as the plan it may have come from.
    public static func estimatedMinutes(_ items: [LiftProgramItemRow]) -> Int {
        minutes(items.reduce(0) { total, item in
            let known = ExerciseCatalog.match(item.exercise)
            let count = Double(item.targetRepsLow ?? 10)
            let one = item.isTimed ? count : count * secondsPerRep
            let work = known?.perSide == true ? one * 2 : one
            return total + max(1, item.targetSets ?? 1) * (Int(work.rounded()) + (item.restSec ?? 90))
        })
    }

    public static func plan(_ request: Request, exercises: [CatalogExercise] = ExerciseCatalog.all) -> [Session] {
        let days = request.weekdays.filter { (1...7).contains($0) }.sorted { mondayFirst($0) < mondayFirst($1) }
        guard !days.isEmpty else { return [] }
        let pool = exercises.filter { $0.level <= request.level && $0.isAvailable(with: request.equipment) }

        let layout: [(Kind, Int)]
        if request.focus == .mobility {
            layout = [(.mobility, 0), (.mobility, 1)]
        } else if days.count <= 3 {
            layout = [(.fullBody, 0), (.fullBody, 1), (.fullBody, 2)]
        } else {
            layout = [(.upperBody, 0), (.lowerBody, 0), (.upperBody, 1), (.lowerBody, 1)]
        }

        var used: [String: Int] = [:]
        var tools: [ExerciseEquipment: Int] = [:]
        var sessions: [Session] = []
        for (kind, variant) in layout.prefix(days.count) {
            let lines = build(kind, variant: variant, request: request, pool: pool, used: &used, tools: &tools)
            guard !lines.isEmpty else { continue }
            sessions.append(Session(kind: kind, variant: variant, weekdays: [], lines: lines))
        }
        guard !sessions.isEmpty else { return [] }
        for (i, day) in days.enumerated() { sessions[i % sessions.count].weekdays.insert(day) }
        return sessions
    }

    private static func mondayFirst(_ weekday: Int) -> Int { (weekday + 5) % 7 }

    private static func pattern(_ kind: Kind, _ variant: Int) -> [ExercisePattern] {
        switch (kind, variant) {
        case (.fullBody, 0): return [.mobility, .squat, .pull, .push, .core, .hinge, .shoulders, .arms, .calves, .core]
        case (.fullBody, 1): return [.mobility, .hinge, .push, .pull, .core, .squat, .arms, .shoulders, .calves, .core]
        case (.fullBody, _): return [.mobility, .squat, .shoulders, .pull, .core, .push, .hinge, .cardio, .arms, .core]
        case (.upperBody, _): return [.mobility, .pull, .push, .shoulders, .pull, .arms, .core, .push, .arms]
        case (.lowerBody, _): return [.mobility, .squat, .hinge, .core, .squat, .calves, .hinge, .core]
        case (.mobility, _): return [.mobility, .mobility, .core, .mobility, .hinge, .mobility, .core, .mobility]
        }
    }

    private static func build(_ kind: Kind, variant: Int, request: Request, pool: [CatalogExercise],
                              used: inout [String: Int], tools: inout [ExerciseEquipment: Int]) -> [Line] {
        let budget = max(5, request.minutes) * 60
        let short = request.minutes <= 20
        var lines: [Line] = []
        var total = 0

        for slot in pattern(kind, variant) {
            let candidates = pool.filter { e in e.pattern == slot && !lines.contains { $0.id == e.id } }
            // Least used in this plan first, then exercises that use the user's tools, then the hardest the
            // chosen level allows, then the tool that had the fewest turns, so everything at home gets used.
            // `min` keeps the library's order on a tie.
            func order(_ e: CatalogExercise) -> Int {
                rank(e, used) * 100 + min(99, tool(e, request, tools).map { tools[$0] ?? 0 } ?? 0)
            }
            guard let pick = candidates.min(by: { order($0) < order($1) }) else { continue }
            let line = prescribe(pick, focus: request.focus, short: short)
            // Always at least three exercises, so a very short session is still a session.
            if total + line.seconds > budget, lines.count >= 3 { continue }
            lines.append(line)
            total += line.seconds
            used[pick.id, default: 0] += 1
            if let tool = tool(pick, request, tools) { tools[tool, default: 0] += 1 }
        }
        // Time left over goes into more sets, spread evenly and never past five.
        var added = true
        while added {
            added = false
            for i in lines.indices where lines[i].sets < 5 && lines[i].exercise.pattern != .mobility {
                let one = lines[i].seconds / lines[i].sets
                if total + one <= budget {
                    lines[i].sets += 1
                    total += one
                    added = true
                }
            }
        }
        return lines
    }

    /// Which of the user's tools an exercise would use: of several that fit, the one with the fewest turns.
    private static func tool(_ e: CatalogExercise, _ request: Request, _ turns: [ExerciseEquipment: Int]) -> ExerciseEquipment? {
        ExerciseEquipment.allCases
            .filter { $0 != .bodyweight && e.equipment.contains($0) && request.equipment.contains($0) }
            .min { (turns[$0] ?? 0) < (turns[$1] ?? 0) }
    }

    private static func rank(_ e: CatalogExercise, _ used: [String: Int]) -> Int {
        (used[e.id] ?? 0) * 100 + (e.equipment.contains(.bodyweight) ? 10 : 0) + (3 - e.level)
    }

    private static func prescribe(_ e: CatalogExercise, focus: Focus, short: Bool) -> Line {
        if e.pattern == .mobility {
            return Line(exercise: e, sets: focus == .mobility ? 2 : 1, count: e.count, restSec: 15)
        }
        switch focus {
        case .strength where !e.isTimed && e.pattern != .core && e.pattern != .cardio:
            return Line(exercise: e, sets: short ? 2 : 3, count: max(5, e.count * 2 / 3), restSec: short ? 75 : 120)
        case .mobility:
            return Line(exercise: e, sets: 2, count: e.count, restSec: 30)
        default:
            return Line(exercise: e, sets: short ? 2 : 3, count: e.count, restSec: short ? 45 : 75)
        }
    }
}
