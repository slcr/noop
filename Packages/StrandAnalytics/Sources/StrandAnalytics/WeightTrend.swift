import Foundation

/// The trend behind daily weigh-ins, which swing by a kilogram or more with water and food alone.
///
/// Days are `yyyy-MM-dd` keys; all arithmetic is in whole days, so clock changes cannot move a reading.
public enum WeightTrend {
    public struct Point: Equatable, Sendable {
        public let day: String
        public let kg: Double
        public init(day: String, kg: Double) { self.day = day; self.kg = kg }
    }

    /// One mean per weigh-in over the 7 days ending on it. Days without a reading add nothing and are not
    /// filled in.
    public static func smoothed(_ points: [Point], windowDays: Int = 7) -> [Point] {
        let dated = points.compactMap { p in dayNumber(p.day).map { ($0, p) } }.sorted { $0.0 < $1.0 }
        return dated.map { number, point in
            let window = dated.filter { $0.0 > number - windowDays && $0.0 <= number }.map(\.1.kg)
            return Point(day: point.day, kg: window.reduce(0, +) / Double(window.count))
        }
    }

    /// Kilograms per week over the last `days`: a least-squares line through the readings. Nil below four
    /// readings or two weeks, where water weight would decide the answer.
    public static func weeklyChange(_ points: [Point], days: Int = 28) -> Double? {
        let dated = points.compactMap { p in dayNumber(p.day).map { (Double($0), p.kg) } }.sorted { $0.0 < $1.0 }
        guard let last = dated.last?.0 else { return nil }
        let recent = dated.filter { $0.0 > last - Double(days) }
        guard recent.count >= 4, let first = recent.first?.0, last - first >= 13 else { return nil }
        let n = Double(recent.count)
        let mx = recent.reduce(0) { $0 + $1.0 } / n, my = recent.reduce(0) { $0 + $1.1 } / n
        let sxx = recent.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) }
        guard sxx > 0 else { return nil }
        return recent.reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / sxx * 7
    }

    /// How far the way from `start` to `target` is done, 0…1. Reaching or passing the target is 1; moving the
    /// wrong way is 0.
    public static func progress(start: Double, current: Double, target: Double) -> Double {
        guard start != target else { return 1 }
        return min(1, max(0, (current - start) / (target - start)))
    }

    /// Days since a fixed origin for a `yyyy-MM-dd` key (proleptic Gregorian), or nil when it is not one.
    static func dayNumber(_ key: String) -> Int? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        let (y, m) = parts[1] <= 2 ? (parts[0] - 1, parts[1] + 12) : (parts[0], parts[1])
        return 365 * y + y / 4 - y / 100 + y / 400 + (153 * (m - 3) + 2) / 5 + parts[2]
    }
}
