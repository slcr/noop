import Foundation

/// The training streak: it grows on days with a workout and waits through rest instead of breaking on it.
///
/// This is the only thing the app calls a streak. Weeks that met the workouts-per-week goal are counted
/// apart (`StreakCalculator.weekly`) and named as weeks on goal.
public enum TrainingStreak {
    public enum DayState: String, Equatable, Sendable {
        case trained
        /// No workout, and earned: the day before had one, or Charge was in its red band.
        case rest
        /// A missed day covered by the week's freeze.
        case frozen
        case missed
        /// Today, before anything has happened. Never ends a streak.
        case open
    }

    public struct Day: Equatable, Identifiable, Sendable {
        /// "yyyy-MM-dd"
        public let key: String
        public let state: DayState
        public var id: String { key }
    }

    public struct Result: Equatable, Sendable {
        /// Training days in the unbroken run.
        public let current: Int
        public let longest: Int
        /// The last seven days, today last.
        public let days: [Day]
        /// Whether a missed day this week would still be covered.
        public let freezeLeft: Bool
    }

    /// - Parameters:
    ///   - trained: day keys with a workout.
    ///   - charge: Charge by day key. A missing score earns nothing.
    ///   - firstWeekday: 1 is Sunday, as in `Calendar`. The freeze comes back at the start of each week.
    public static func evaluate(trained: Set<String>, charge: [String: Double], today: String,
                                firstWeekday: Int = 2) -> Result {
        guard let end = Baselines.isoEpochDay(today) else {
            return Result(current: 0, longest: 0, days: [], freezeLeft: true)
        }
        let trainedDays = Set(trained.compactMap(Baselines.isoEpochDay).filter { $0 <= end })
        let red = Set(charge.filter { RecoveryScorer.band($0.value) == "red" }.keys.compactMap(Baselines.isoEpochDay))
        let start = min(trainedDays.min() ?? end, end - 6)

        var current = 0, longest = 0
        var frozenWeek: Int?
        var states: [Int: DayState] = [:]
        for day in start...end {
            let week = weekStart(day, firstWeekday: firstWeekday)
            let state: DayState
            if trainedDays.contains(day) {
                current += 1
                longest = max(longest, current)
                state = .trained
            } else if trainedDays.contains(day - 1) || red.contains(day) {
                state = .rest
            } else if day == end {
                state = .open
            } else if current > 0, frozenWeek != week {
                frozenWeek = week
                state = .frozen
            } else {
                current = 0
                state = .missed
            }
            states[day] = state
        }
        return Result(current: current, longest: longest,
                      days: (end - 6...end).map { Day(key: key($0), state: states[$0] ?? .missed) },
                      freezeLeft: frozenWeek != weekStart(end, firstWeekday: firstWeekday))
    }

    /// Day 0 of the epoch was a Thursday.
    private static func weekStart(_ day: Int, firstWeekday: Int) -> Int {
        let weekday = ((day + 4) % 7 + 7) % 7 + 1
        return day - (weekday - firstWeekday + 7) % 7
    }

    private static func key(_ epochDay: Int) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? utc.timeZone
        let c = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(epochDay) * 86_400))
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
