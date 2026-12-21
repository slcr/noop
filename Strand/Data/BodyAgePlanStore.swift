import Foundation
import StrandAnalytics
import WhoopStore

/// The running Body Age plan: the steps, when it began and where it is heading. One at a time, on this device.
struct ActiveBodyAgePlan: Codable, Equatable {
    var plan: BodyAgePlan.Plan
    /// The Body Age it aims for.
    var target: Double
    /// The Saturday that closes week 1. Weeks run Sunday to Saturday, like Body Age itself.
    var firstSaturday: String

    static let key = "bodyAge.plan"

    static func stored(_ d: UserDefaults = .standard) -> ActiveBodyAgePlan? {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    static func save(_ plan: ActiveBodyAgePlan?, _ d: UserDefaults = .standard) {
        if let plan, let data = try? JSONEncoder().encode(plan) { d.set(data, forKey: key) } else { d.removeObject(forKey: key) }
    }

    /// The Saturday that closes the week `day` is in.
    @MainActor static func closingSaturday(_ day: String) -> String {
        IntelligenceEngine.saturdayKey(onOrBefore: BodyAgeWeekly.shift(day, by: 6) ?? day)
    }

    /// Starts this week, or next week when fewer than four days of this one are left.
    @MainActor static func start(_ plan: BodyAgePlan.Plan, target: Double, today: String) -> ActiveBodyAgePlan {
        var first = closingSaturday(today)
        if let cutoff = BodyAgeWeekly.shift(first, by: -3), today > cutoff { first = BodyAgeWeekly.shift(first, by: 7) ?? first }
        return ActiveBodyAgePlan(plan: plan, target: target, firstSaturday: first)
    }

    /// The running week, from 1. Past the last one the plan is over.
    @MainActor func week(on day: String) -> Int {
        guard let a = BodyAgeSnapshot.date(firstSaturday), let b = BodyAgeSnapshot.date(Self.closingSaturday(day)),
              let days = Calendar.current.dateComponents([.day], from: a, to: b).day else { return 1 }
        return max(1, days / 7 + 1)
    }

    @MainActor func isOver(on day: String) -> Bool { week(on: day) > plan.weeks }
}

/// This week so far, for the habits a plan moves. A habit without a reading is missing, never zero.
enum BodyAgeThisWeek {
    @MainActor
    static func load(_ repo: Repository, now: Date = Date()) async -> [String: Double] {
        let today = Repository.dayString(now)
        guard let from = BodyAgeWeekly.shift(ActiveBodyAgePlan.closingSaturday(today), by: -6),
              let start = BodyAgeSnapshot.date(from) else { return [:] }
        let days = await repo.dailyMetrics(fromDay: from, toDay: today)
        let rows = await repo.workoutRows()
        return values(days: days, workouts: rows, from: from, start: Int(start.timeIntervalSince1970),
                      now: Int(now.timeIntervalSince1970), today: today)
    }

    /// Averages are taken as Body Age takes them: steps from finished days, regularity from three nights.
    static func values(days: [DailyMetric], workouts: [WorkoutRow], from: String, start: Int, now: Int,
                       today: String) -> [String: Double] {
        let week = days.filter { $0.day >= from && $0.day <= today }
        let nights = week.compactMap(\.totalSleepMin).filter { $0 > 0 }.map { $0 / 60 }
        let steps = week.filter { $0.day < today }.compactMap(\.steps).map(Double.init)
        func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        var out: [String: Double] = [:]
        out["sleep"] = mean(nights)
        out["steps"] = mean(steps)
        out["consistency"] = VitalityEngine.sleepConsistency(nightlyHours: nights)
        out["strength"] = strengthMinutes(workouts, from: start, to: now)
        return out
    }

    static func strengthMinutes(_ workouts: [WorkoutRow], from: Int, to: Int) -> Double {
        workouts.filter { $0.startTs >= from && $0.startTs <= to && PersonalGoals.isStrength($0.sport) }
            .reduce(0) { $0 + PersonalGoals.minutes($1) }
    }
}
