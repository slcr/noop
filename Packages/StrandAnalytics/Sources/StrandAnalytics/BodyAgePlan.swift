import Foundation

// BodyAgePlan.swift — from a target Body Age to small weekly steps.
//
// The plan only moves habits: steps, sleep, regularity, strength and alcohol. Resting heart rate and HRV
// follow from them and cannot be decided on, and stopping smoking is not something to do by the week.
// Every habit moves the same share of its way toward a sensible end point, and that share is the smallest
// one whose price, by the engine that scores the week, closes the gap. No habit is asked for more than the
// others, and none for more than `weeklyStep` in a week, which is what decides how long the plan takes.
public enum BodyAgePlan {

    /// The habits a plan can move, in display order. Same keys as the engine's contributions.
    public static let keys = ["steps", "sleep", "consistency", "strength", "alcohol"]

    /// The most a habit is asked to change in one week, in its own unit.
    static func weeklyStep(_ key: String) -> Double {
        switch key {
        case "steps": return 500          // steps a day
        case "sleep": return 0.25         // hours a night
        case "consistency": return 0.02   // share
        case "strength": return 10        // minutes a week
        case "alcohol": return 2          // drinks a week
        default: return 0
        }
    }

    /// Where a habit stops: as far as the plan would take it, or nil when it is already there.
    static func end(_ key: String, from value: Double) -> Double? {
        switch key {
        case "steps": return value < 10_000 ? 10_000 : nil
        case "sleep": return value < 7 ? 7 : value > 8 ? 8 : nil
        case "consistency": return value < 0.9 ? 0.9 : nil
        case "strength": return value < VitalityEngine.strengthPeakMinutes ? VitalityEngine.strengthPeakMinutes : nil
        // 25 g a day, below which the engine sees no difference.
        case "alcohol":
            let limit = (25 * 7 / VitalityEngine.gramsPerDrink).rounded(.down)
            return value > limit ? limit : nil
        default: return nil
        }
    }

    public struct Step: Equatable, Codable, Sendable, Identifiable {
        public let key: String
        public let from: Double
        public let to: Double
        public var id: String { key }
        public init(key: String, from: Double, to: Double) { self.key = key; self.from = from; self.to = to }

        /// The value to aim for in week `week` (1-based) of `weeks`.
        public func goal(week: Int, of weeks: Int) -> Double {
            from + (to - from) * Double(min(max(week, 0), weeks)) / Double(max(1, weeks))
        }

        /// How far along `value` is toward `goal`, 0…1. Lower is better where the plan lowers the value.
        public func progress(_ value: Double, goal: Double) -> Double {
            if to >= from { return goal > 0 ? min(1, max(0, value / goal)) : 1 }
            return value <= goal ? 1 : min(1, max(0, goal / value))
        }
    }

    public struct Plan: Equatable, Codable, Sendable {
        /// Years the plan takes off when every step is reached.
        public let years: Double
        public let weeks: Int
        public let steps: [Step]
        public init(years: Double, weeks: Int, steps: [Step]) { self.years = years; self.weeks = weeks; self.steps = steps }
    }

    /// Years `to` differs from `from` for one habit, by the engine (negative = younger).
    private static func price(_ key: String, _ from: Double, _ to: Double, age: Double) -> Double {
        func offset(_ v: Double) -> Double {
            var i = VitalityEngine.Inputs(chronoAge: age)
            switch key {
            case "steps": i.steps = v
            case "sleep": i.sleepHours = v
            case "consistency": i.sleepConsistency = v
            case "strength": i.strengthMinutes = v
            case "alcohol": i.drinksPerWeek = v
            default: break
            }
            return VitalityEngine.offsetYears(i)
        }
        return offset(to) - offset(from)
    }

    private static func movable(_ inputs: [String: Double]) -> [(key: String, from: Double, end: Double)] {
        keys.compactMap { key in inputs[key].flatMap { v in end(key, from: v).map { (key, v, $0) } } }
    }

    /// The most years these habits can take off from where they are now.
    public static func reach(_ inputs: [String: Double], age: Double) -> Double {
        -movable(inputs).reduce(0) { $0 + price($1.key, $1.from, $1.end, age: age) }
    }

    /// The plan that takes `years` off (positive), or as many as the habits can give. Nil when there is
    /// nothing to gain.
    public static func make(_ inputs: [String: Double], age: Double, years: Double) -> Plan? {
        let habits = movable(inputs)
        let reach = reach(inputs, age: age), goal = min(years, reach)
        guard goal > 0.01 else { return nil }
        func gained(_ share: Double) -> Double {
            -habits.reduce(0) { $0 + price($1.key, $1.from, $1.from + ($1.end - $1.from) * share, age: age) }
        }
        // More of the way never gains less, so halving finds the smallest share that is enough.
        var lo = 0.0, hi = 1.0
        for _ in 0..<40 { let mid = (lo + hi) / 2; if gained(mid) >= goal { hi = mid } else { lo = mid } }
        let steps = habits.map { Step(key: $0.key, from: $0.from, to: $0.from + ($0.end - $0.from) * hi) }
        let weeks = steps.map { Int((abs($0.to - $0.from) / weeklyStep($0.key)).rounded(.up)) }.max() ?? 1
        return Plan(years: goal, weeks: max(1, weeks), steps: steps)
    }
}
