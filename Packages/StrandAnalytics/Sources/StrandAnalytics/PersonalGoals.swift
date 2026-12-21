import Foundation
import WhoopStore

/// The user's own targets and how far along they are. Zero means the goal is not set.
public enum PersonalGoals {
    public enum Kind: String, CaseIterable, Sendable {
        case steps, sleep, workouts, strength, activeMinutes, weight

        /// Counted from the start of the week rather than for one day.
        public var isWeekly: Bool { self == .workouts || self == .strength || self == .activeMinutes }
    }

    public struct Progress: Equatable, Identifiable, Sendable {
        public let kind: Kind
        /// Nil when there is no reading to judge by, which is not the same as zero.
        public let value: Double?
        public let target: Double
        public let fraction: Double
        public var id: String { kind.rawValue }
        public var isReached: Bool { value != nil && fraction >= 1 }

        public init(kind: Kind, value: Double?, target: Double, fraction: Double? = nil) {
            self.kind = kind
            self.value = value
            self.target = target
            self.fraction = fraction ?? min(1, max(0, (value ?? 0) / max(target, .leastNonzeroMagnitude)))
        }
    }

    /// The week's workouts folded into the three weekly counts.
    public struct Week: Equatable, Sendable {
        public var workouts = 0
        public var strength = 0
        public var activeMinutes = 0.0
        public init() {}
    }

    /// Fold workouts that started in `[from, to)`.
    public static func week(_ rows: [WorkoutRow], from: Int, to: Int) -> Week {
        rows.filter { $0.startTs >= from && $0.startTs < to }.reduce(into: Week()) { week, row in
            week.workouts += 1
            if isStrength(row.sport) { week.strength += 1 }
            week.activeMinutes += minutes(row)
        }
    }

    /// A workout's length in minutes: its recorded duration, else its span.
    public static func minutes(_ row: WorkoutRow) -> Double {
        (row.durationS ?? Double(max(0, row.endTs - row.startTs))) / 60
    }

    /// Whether a workout's sport is strength work, under the names WHOOP, Apple Health, Hevy and NOOP use.
    public static func isStrength(_ sport: String) -> Bool {
        let name = sport.lowercased()
        return ["strength", "weightlift", "powerlift", "bodybuild", "functional fitness", "calisthenics"].contains { name.contains($0) }
    }
}
