import Foundation
import WhoopStore

/// One calendar week of training, day by day, and what stood out in it.
///
/// Weeks are the calendar's own (`weekOfYear`), the same weeks `PersonalGoals.week` is counted over, so
/// the strip, the streak and the goals can never disagree about which workouts belong to a week.
public enum TrainingWeek {

    public struct Day: Equatable, Identifiable, Sendable {
        public let start: Date
        public var sessions = 0
        public var strengthMinutes = 0.0
        public var cardioMinutes = 0.0
        public var minutes: Double { strengthMinutes + cardioMinutes }
        public var id: Date { start }
    }

    public struct Summary: Equatable, Sendable {
        public let interval: DateInterval
        public let days: [Day]
        public var sessions: Int { days.reduce(0) { $0 + $1.sessions } }
        public var strengthMinutes: Double { days.reduce(0) { $0 + $1.strengthMinutes } }
        public var cardioMinutes: Double { days.reduce(0) { $0 + $1.cardioMinutes } }
        public var minutes: Double { strengthMinutes + cardioMinutes }
    }

    /// The week `offset` weeks from the one holding `date`. Strength is `PersonalGoals.isStrength`;
    /// everything else counts as cardio.
    public static func summary(_ rows: [WorkoutRow], containing date: Date, offset: Int = 0,
                               calendar: Calendar = .current) -> Summary {
        let interval = week(containing: date, offset: offset, calendar: calendar)
        var days = (0..<7).map {
            Day(start: calendar.date(byAdding: .day, value: $0, to: interval.start) ?? interval.start)
        }
        for row in self.rows(rows, in: interval) {
            let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
            // Whole calendar days, so a week with a clock change still files each workout under its day.
            guard let index = calendar.dateComponents([.day], from: interval.start, to: start).day,
                  days.indices.contains(index) else { continue }
            days[index].sessions += 1
            if PersonalGoals.isStrength(row.sport) {
                days[index].strengthMinutes += PersonalGoals.minutes(row)
            } else {
                days[index].cardioMinutes += PersonalGoals.minutes(row)
            }
        }
        return Summary(interval: interval, days: days)
    }

    public static func week(containing date: Date, offset: Int = 0, calendar: Calendar = .current) -> DateInterval {
        let shifted = calendar.date(byAdding: .weekOfYear, value: offset, to: date) ?? date
        return calendar.dateInterval(of: .weekOfYear, for: shifted) ?? DateInterval(start: shifted, duration: 7 * 86_400)
    }

    /// Workouts that started inside `interval`, its end excluded.
    public static func rows(_ rows: [WorkoutRow], in interval: DateInterval) -> [WorkoutRow] {
        let from = Int(interval.start.timeIntervalSince1970), to = Int(interval.end.timeIntervalSince1970)
        return rows.filter { $0.startTs >= from && $0.startTs < to }
    }

    /// Workouts per week, newest first, from the week holding `now` back to the oldest workout's.
    /// Always holds at least the running week. Workouts dated after it are left out.
    public static func counts(_ rows: [WorkoutRow], now: Date, calendar: Calendar = .current) -> [Int] {
        let starts = rows.map(\.startTs).sorted(by: >)
        var next = 0
        var counts: [Int] = []
        repeat {
            let interval = week(containing: now, offset: -counts.count, calendar: calendar)
            let from = Int(interval.start.timeIntervalSince1970), to = Int(interval.end.timeIntervalSince1970)
            var count = 0
            while next < starts.count, starts[next] >= from {
                if starts[next] < to { count += 1 }
                next += 1
            }
            counts.append(count)
        } while next < starts.count
        return counts
    }

    public struct SportTime: Equatable, Identifiable, Sendable {
        public let sport: String
        public let sessions: Int
        public let minutes: Double
        public var id: String { sport }
    }

    /// Where the time went, most first. `sport` names a workout's sport, so rows two sources spell
    /// differently land together.
    public static func timeBySport(_ rows: [WorkoutRow], sport: (WorkoutRow) -> String) -> [SportTime] {
        Dictionary(grouping: rows, by: sport)
            .map { SportTime(sport: $0.key, sessions: $0.value.count,
                             minutes: $0.value.reduce(0) { $0 + PersonalGoals.minutes($1) }) }
            .sorted { ($1.minutes, $0.sport) < ($0.minutes, $1.sport) }
    }

    public struct Record: Equatable, Identifiable, Sendable {
        public enum Kind: String, CaseIterable, Sendable { case distance, duration }
        public let kind: Kind
        public let sport: String
        /// Metres or minutes.
        public let value: Double
        public let startTs: Int
        public var id: String { "\(kind.rawValue)|\(sport)" }
    }

    /// Earlier sessions a sport needs before beating them means anything.
    public static let minimumHistory = 3

    /// Sessions in `interval` that went further or longer than every session of the same sport in the
    /// year before it. At most one of each kind per sport.
    public static func records(_ rows: [WorkoutRow], in interval: DateInterval, calendar: Calendar = .current,
                               sport: (WorkoutRow) -> String) -> [Record] {
        let yearBefore = calendar.date(byAdding: .year, value: -1, to: interval.start) ?? interval.start
        let earlier = Dictionary(grouping: self.rows(rows, in: DateInterval(start: yearBefore, end: interval.start)),
                                 by: sport)
        let week = Dictionary(grouping: self.rows(rows, in: interval), by: sport)
        return week.keys.sorted().flatMap { name in
            Record.Kind.allCases.compactMap { kind -> Record? in
                func value(_ row: WorkoutRow) -> Double? {
                    let v = kind == .distance ? row.distanceM : PersonalGoals.minutes(row)
                    return v.flatMap { $0 > 0 ? $0 : nil }
                }
                let before = (earlier[name] ?? []).compactMap(value)
                guard before.count >= minimumHistory, let bar = before.max(),
                      let best = (week[name] ?? []).compactMap({ row in value(row).map { ($0, row.startTs) } })
                        .max(by: { $0.0 < $1.0 }),
                      best.0 > bar else { return nil }
                return Record(kind: kind, sport: name, value: best.0, startTs: best.1)
            }
        }
    }
}

/// One session against the ones before it.
public enum SessionComparison {
    public enum Metric: String, CaseIterable, Sendable {
        /// Seconds per kilometre, for everything but rides.
        case pace
        /// Kilometres per hour, for rides.
        case speed
        /// Minutes.
        case duration
        /// Beats per minute.
        case averageHR
        /// Effort on the stored 0 to 100 scale.
        case effort
    }

    public struct Line: Equatable, Identifiable, Sendable {
        public let metric: Metric
        public let value: Double
        /// The earlier sessions that recorded this metric, oldest first.
        public let earlier: [Double]
        public var average: Double { earlier.reduce(0, +) / Double(earlier.count) }
        public var id: String { metric.rawValue }
    }

    public struct Result: Equatable, Sendable {
        /// How many earlier sessions were looked at, 3 to 5.
        public let sessions: Int
        public let lines: [Line]
    }

    /// Compare `row` with the latest `limit` sessions of its sport that started before it. `sameSport` must
    /// already hold only that sport. nil with fewer than three of them. A metric needs a value here and in
    /// at least three of the earlier sessions.
    public static func compare(_ row: WorkoutRow, with sameSport: [WorkoutRow], limit: Int = 5) -> Result? {
        let earlier = Array(sameSport.filter { $0.startTs < row.startTs }
            .sorted { $0.startTs > $1.startTs }.prefix(limit).reversed())
        guard earlier.count >= TrainingWeek.minimumHistory else { return nil }
        let lines = Metric.allCases.compactMap { metric -> Line? in
            if metric == .pace, row.ride != nil { return nil }
            if metric == .speed, row.ride == nil { return nil }
            let values = earlier.compactMap { value(metric, $0) }
            guard let own = value(metric, row), values.count >= TrainingWeek.minimumHistory else { return nil }
            return Line(metric: metric, value: own, earlier: values)
        }
        return lines.isEmpty ? nil : Result(sessions: earlier.count, lines: lines)
    }

    static func value(_ metric: Metric, _ row: WorkoutRow) -> Double? {
        let minutes = PersonalGoals.minutes(row)
        switch metric {
        case .pace, .speed:
            guard let metres = row.distanceM, metres > 0, minutes > 0 else { return nil }
            let km = metres / 1000
            return metric == .pace ? minutes * 60 / km : km / (minutes / 60)
        case .duration: return minutes > 0 ? minutes : nil
        case .averageHR: return row.avgHr.flatMap { $0 > 0 ? Double($0) : nil }
        case .effort: return row.strain
        }
    }
}
