import Foundation
import StrandAnalytics

/// Where the personal goals live: plain defaults, one number per goal, zero for "not set".
enum GoalStore {
    static func key(_ kind: PersonalGoals.Kind) -> String { "goals.\(kind.rawValue)" }
    /// The weight when the weight goal was set, so progress has somewhere to start from.
    static let weightStartKey = "goals.weightStart"

    static func target(_ kind: PersonalGoals.Kind, _ d: UserDefaults = .standard) -> Double {
        d.double(forKey: key(kind))
    }

    static func set(_ value: Double, for kind: PersonalGoals.Kind, currentWeight: Double? = nil,
                    _ d: UserDefaults = .standard) {
        d.set(max(0, value), forKey: key(kind))
        guard kind == .weight else { return }
        if value > 0, let currentWeight { d.set(currentWeight, forKey: weightStartKey) }
        if value <= 0 { d.removeObject(forKey: weightStartKey) }
    }

    /// The set goals with their progress, in display order.
    static func progress(week: PersonalGoals.Week, longTerm: PersonalGoals.LongTerm = .init(), stepsToday: Double?, sleepHours: Double?, weightKg: Double?,
                         _ d: UserDefaults = .standard) -> [PersonalGoals.Progress] {
        PersonalGoals.Kind.allCases.compactMap { kind in
            let target = target(kind, d)
            guard target > 0 else { return nil }
            switch kind {
            case .steps: return .init(kind: kind, value: stepsToday, target: target)
            case .sleep: return .init(kind: kind, value: sleepHours, target: target)
            case .workouts: return .init(kind: kind, value: Double(week.workouts), target: target)
            case .strength: return .init(kind: kind, value: Double(week.strength), target: target)
            case .activeMinutes: return .init(kind: kind, value: week.activeMinutes, target: target)
            case .workoutsMonth: return .init(kind: kind, value: Double(longTerm.workoutsMonth), target: target)
            case .workoutsYear: return .init(kind: kind, value: Double(longTerm.workoutsYear), target: target)
            case .distanceYear: return .init(kind: kind, value: longTerm.kilometresYear, target: target)
            case .weight:
                let start = d.object(forKey: weightStartKey) as? Double
                let fraction = weightKg.map {
                    WeightTrend.progress(start: start ?? $0, current: $0, target: target)
                }
                return .init(kind: kind, value: weightKg, target: target, fraction: fraction ?? 0)
            }
        }
    }
}
