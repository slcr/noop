import Foundation

// BodyAgeOutlook.swift — pace of aging and the long-range outlook for the weekly Body Age.
//
// Both read the weekly Body Age OFFSET (body age − real age, the sum of the stored factor years), never
// the body age itself: the real age steps by a whole year on a birthday, the offset does not.
//
// PACE is how fast body age has moved against the calendar: 1.0× means it kept step with real time,
// below 1 the offset shrank (younger against your age), above 1 it grew. It is the trend of the weekly
// offsets, so with few weeks it is mostly noise: one week moves the offset by several tenths of a year,
// and a least-squares slope through eight such weeks swings by years per year. The slope is therefore
// shrunk toward "no drift" by how uncertain it is, and the pace is only called established once the
// data, not the assumption, decides it. Until then callers show how many more weeks are needed.
//
// The OUTLOOK carries today's offset forward unchanged: with the same habits the model scores the same
// offset at any age, so that is its own answer to "if nothing changes". The pace is deliberately not
// extrapolated here. A habit trend measured over months says nothing about two decades, and run forward
// it reaches the most or least the model can score within a few years, after which no change to today's
// inputs moves the result. It is a wellness illustration, never a forecast.
public enum BodyAgeOutlook {

    /// One stored week: a day count on any one calendar (only differences matter) and that week's offset
    /// in years (positive = older than your age).
    public struct WeekOffset: Equatable, Sendable {
        public let day: Int
        public let offset: Double
        public init(day: Int, offset: Double) { self.day = day; self.offset = offset }
    }

    public struct Pace: Equatable, Sendable {
        /// Years of body age per calendar year, inside `displayRange`.
        public let pace: Double
        /// The likely range (one standard deviation either side), inside `displayRange`.
        public let low: Double
        public let high: Double
        /// Weeks the estimate was fitted on.
        public let weeks: Int
        /// False while the range is still wider than `maxSD` or there are fewer than `minWeeks` weeks:
        /// the number is then mostly the "no drift" assumption and should not be shown as a finding.
        public let established: Bool
        /// More weekly values needed before it is established, at this scatter. Zero once it is, nil when
        /// the weeks vary so much that even a full window of them would not settle it.
        public let weeksNeeded: Int?
    }

    /// How far the offset is assumed to drift in a year before any data says so (years per year, one SD).
    static let priorSD = 1.0
    /// The least week-to-week scatter assumed (years), so a few weeks that happen to fall on a line do
    /// not pass for a precise trend.
    static let noiseFloor = 0.3
    /// The most one week is taken to resemble the week before it.
    static let maxCorrelation = 0.7
    public static let minWeeks = 8
    /// The widest one-SD range (years per year) at which the pace counts as established.
    static let maxSD = 0.5
    public static let displayRange: ClosedRange<Double> = -1.0...3.0
    /// Only weeks this recent count: a pace is about the last year, not a lifetime.
    public static let windowDays = 365

    private static func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(r.upperBound, max(r.lowerBound, v)) }

    /// The posterior drift (years per year) and its SD for weeks at `days` with the given residual scatter.
    private static func drift(days: [Int], slope: Double?, scatter: Double) -> (mean: Double, sd: Double) {
        let t = days.map { Double($0) / 365.25 }
        guard t.count >= 2, let slope else { return (0, priorSD) }
        let mean = t.reduce(0, +) / Double(t.count)
        let sxx = t.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
        guard sxx > 0 else { return (0, priorSD) }
        let se = scatter / sxx.squareRoot()
        let precision = 1 / (se * se) + 1 / (priorSD * priorSD)
        return ((slope / (se * se)) / precision, 1 / precision.squareRoot())
    }

    /// The pace from the weekly offsets, or nil when there are none in the window. Weeks may come in any
    /// order; the newest one anchors the window.
    public static func pace(_ all: [WeekOffset]) -> Pace? {
        guard let newest = all.map(\.day).max() else { return nil }
        let weeks = all.filter { newest - $0.day < windowDays }.sorted { $0.day < $1.day }
        let n = weeks.count
        let t = weeks.map { Double($0.day) / 365.25 }
        let y = weeks.map(\.offset)
        let tMean = t.reduce(0, +) / Double(n), yMean = y.reduce(0, +) / Double(n)
        var sxx = 0.0, sxy = 0.0
        for i in 0..<n { sxx += (t[i] - tMean) * (t[i] - tMean); sxy += (t[i] - tMean) * (y[i] - yMean) }
        let slope: Double? = sxx > 0 ? sxy / sxx : nil
        var scatter = noiseFloor
        if let slope, n > 2 {
            var ssr = 0.0
            let residuals = (0..<n).map { y[$0] - yMean - slope * (t[$0] - tMean) }
            for r in residuals { ssr += r * r }
            scatter = max(noiseFloor, (ssr / Double(n - 2)).squareRoot())
            // A good or bad spell lasts longer than a week, so neighbouring weeks are partly the same
            // evidence. Counting them as independent would make the range too narrow.
            if n >= minWeeks, ssr > 1e-9 {
                var shared = 0.0
                for i in 1..<n where weeks[i].day - weeks[i - 1].day == 7 { shared += residuals[i] * residuals[i - 1] }
                let correlation = min(maxCorrelation, max(0, shared / ssr))
                scatter *= ((1 + correlation) / (1 - correlation)).squareRoot()
            }
        }
        let d = drift(days: weeks.map(\.day), slope: slope, scatter: scatter)
        let established = n >= minWeeks && d.sd <= maxSD

        // How many more weekly values, seven days apart at the same scatter, until it is established.
        var needed: Int? = 0
        if !established {
            var days = weeks.map(\.day)
            needed = nil
            // Past a full window every new week pushes an old one out, so more would not help.
            for more in 1...(windowDays / 7 + 1) {
                days.append((days.last ?? 0) + 7)
                // Older weeks fall out of the window as new ones arrive.
                let last = days[days.count - 1]
                days.removeAll { last - $0 >= windowDays }
                if days.count >= minWeeks, drift(days: days, slope: 0, scatter: scatter).sd <= maxSD {
                    needed = more
                    break
                }
            }
        }
        return Pace(pace: clamp(1 + d.mean, displayRange),
                    low: clamp(1 + d.mean - d.sd, displayRange),
                    high: clamp(1 + d.mean + d.sd, displayRange),
                    weeks: n, established: established, weeksNeeded: needed)
    }

    /// One year of the outlook.
    public struct Point: Equatable, Sendable, Identifiable {
        /// Years from now.
        public let year: Int
        public let age: Double
        public let bodyAge: Double
        public var id: Int { year }
    }

    /// Body age for each year from now to `horizon` with the offset held: `chronoAge + year + offset`,
    /// inside the engine's body-age clamp.
    public static func outlook(chronoAge: Double, offset: Double, horizon: Int = 20) -> [Point] {
        (0...max(0, horizon)).map { year in
            let age = chronoAge + Double(year)
            return Point(year: year, age: age,
                         bodyAge: clamp(age + offset, VitalityEngine.minBodyAge...VitalityEngine.maxBodyAge))
        }
    }
}

public extension VitalityEngine {
    /// The Body Age offset in years (positive = older) for `inputs`, counting only `factors` when given.
    /// Unclamped, so two calls can be subtracted to price a change in one input.
    static func offsetYears(_ inputs: Inputs, factors: Set<String>? = nil) -> Double {
        contributions(inputs).filter { factors?.contains($0.key) ?? true }.reduce(0) { $0 + $1.years }
    }
}
