import Foundation

/// Up to three targets for the running week, each one step above what the user has done lately.
///
/// They are derived from the four full weeks before this one, so they hold still while the week runs.
public enum WeeklyQuests {
    public enum Kind: String, CaseIterable, Sendable {
        /// Nights that reached `threshold` hours.
        case sleepNights
        /// Days that reached `threshold` steps.
        case stepDays
        case strength
        case workouts
        /// Training minutes in the week.
        case activeMinutes
    }

    public struct Quest: Equatable, Identifiable, Sendable {
        public let kind: Kind
        /// The per-day bar for the day-counting kinds: hours or steps.
        public let threshold: Double?
        public let target: Double
        public let value: Double
        /// What the target was raised from: the average of the weeks it was derived from.
        public let usual: Double
        public var id: String { kind.rawValue }
        public var isDone: Bool { value >= target }
        public var fraction: Double { min(1, max(0, value / max(target, 1))) }
    }

    /// One calendar week of readings.
    public struct Week: Equatable, Sendable {
        /// Hours asleep, one entry per night with a reading.
        public var sleepHours: [Double]
        /// Steps, one entry per day with a reading.
        public var steps: [Double]
        public var training: PersonalGoals.Week
        public init(sleepHours: [Double] = [], steps: [Double] = [], training: PersonalGoals.Week = .init()) {
            self.sleepHours = sleepHours
            self.steps = steps
            self.training = training
        }
    }

    /// Weeks a target is derived from, and how many of them need readings.
    public static let historyWeeks = 4
    static let minimumWeeks = 2
    /// Readings a week needs before its nights or days say something about a usual week.
    static let minimumDays = 4

    /// One quest for sleep, one for training and one for moving, in that order; a group without enough
    /// history is left out. `past` holds full weeks only, in any order.
    public static func derive(current: Week, past: [Week]) -> [Quest] {
        [sleep(current, past), training(current, past), movement(current, past)].compactMap { $0 }
    }

    private static func sleep(_ now: Week, _ past: [Week]) -> Quest? {
        days(.sleepNights, now.sleepHours, past.map(\.sleepHours)) { usual in
            // The half hour at or under the usual night, inside what is generally recommended.
            min(8, max(6.5, (usual * 2).rounded(.down) / 2))
        }
    }

    private static func movement(_ now: Week, _ past: [Week]) -> Quest? {
        if let steps = days(.stepDays, now.steps, past.map(\.steps), bar: { usual in
            min(12_000, max(3000, (usual / 500).rounded() * 500))
        }) { return steps }
        let trained = past.map(\.training.activeMinutes).filter { $0 > 0 }
        guard trained.count >= minimumWeeks else { return nil }
        let usual = trained.reduce(0, +) / Double(trained.count)
        return Quest(kind: .activeMinutes, threshold: nil, target: (usual * 1.1 / 5).rounded(.up) * 5,
                     value: now.training.activeMinutes, usual: usual)
    }

    /// Strength work when it is a habit already, otherwise workouts of any kind.
    private static func training(_ now: Week, _ past: [Week]) -> Quest? {
        guard past.filter({ $0.training.workouts > 0 }).count >= minimumWeeks else { return nil }
        func usual(_ value: (PersonalGoals.Week) -> Int) -> Double {
            Double(past.reduce(0) { $0 + value($1.training) }) / Double(past.count)
        }
        let strength = usual(\.strength)
        if strength >= 1 {
            // Four is plenty: more would leave no day between two sessions.
            return Quest(kind: .strength, threshold: nil, target: next(strength, cap: 4),
                         value: Double(now.training.strength), usual: strength)
        }
        let workouts = usual(\.workouts)
        // Never seven: every week keeps a rest day.
        return Quest(kind: .workouts, threshold: nil, target: next(workouts, cap: 6),
                     value: Double(now.training.workouts), usual: workouts)
    }

    /// Days that reached a bar set from the user's own average day.
    private static func days(_ kind: Kind, _ now: [Double], _ past: [[Double]], bar: (Double) -> Double) -> Quest? {
        let weeks = past.filter { $0.count >= minimumDays }
        guard weeks.count >= minimumWeeks else { return nil }
        let all = weeks.flatMap { $0 }
        let threshold = bar(all.reduce(0, +) / Double(all.count))
        // Per seven days, so a week with a gap in its readings does not look like a worse one.
        let usual = Double(all.filter { $0 >= threshold }.count) / Double(all.count) * 7
        return Quest(kind: kind, threshold: threshold, target: next(usual, cap: 7),
                     value: Double(now.filter { $0 >= threshold }.count), usual: usual)
    }

    /// The next whole number up, within `cap`. Someone already past the cap keeps it as the target.
    private static func next(_ usual: Double, cap: Double) -> Double {
        min(cap, usual.rounded(.down) + 1)
    }
}
