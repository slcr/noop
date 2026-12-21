import Foundation
import StrandAnalytics
import WhoopStore

/// Weekly Body Age / Vitality rows: one set per Saturday, computed from that week's 7 days (Sunday →
/// Saturday), keyed to that Saturday so a row is never dated in the future. The newest row is the
/// latest Saturday on or before today: on the Saturday itself it still refines, and from Sunday on
/// every recompute reproduces it until the next Saturday's row lands. The current day's steps are
/// left out because the count is still climbing; its sleep, resting HR and HRV come from last night and
/// are complete.
///
/// Alongside the headline it stores each factor's years offset and its 7-day input value, keyed by the
/// same Saturday, so the breakdown the UI shows is the exact decomposition of the stored number and
/// never a separate recompute that could disagree with it.
@MainActor
enum BodyAgeWeekly {
    static let bodyAgeKey = "body_age"
    static let vitalityKey = "vitality"
    /// The factors in display order. VitalityEngine contribution keys.
    static let factorKeys = ["rhr", "hrv", "sleep", "consistency", "steps"]
    nonisolated static func yearsKey(_ factor: String) -> String { "body_age_f_\(factor)" }
    nonisolated static func inputKey(_ factor: String) -> String { "body_age_in_\(factor)" }

    /// How many past Saturdays a recompute refreshes, newest first. Each needs its full window inside
    /// the days passed in, so a short recompute window simply covers fewer weeks.
    static let weeksBack = 8

    /// The Saturdays to (re)compute: the latest one on or before `newestDay`, then earlier ones whose
    /// Sunday→Saturday window starts on or after `oldestDay`.
    static func saturdays(oldestDay: String, newestDay: String) -> [String] {
        var out: [String] = []
        var sat = IntelligenceEngine.saturdayKey(onOrBefore: newestDay)
        for _ in 0..<weeksBack {
            guard let start = shift(sat, by: -6), start >= oldestDay else { break }
            out.append(sat)
            guard let prev = shift(sat, by: -7) else { break }
            sat = prev
        }
        return out
    }

    /// The metric rows for one Saturday, or empty when fewer than `VitalityEngine.minFactors` inputs
    /// exist in its window. `days` may hold any range; only the Sunday→Saturday window is read, and
    /// steps only from days before `today`.
    static func rows(satKey: String, days: [DailyMetric], age: Int, today: String) -> [MetricPoint] {
        guard age > 0, let from = shift(satKey, by: -6) else { return [] }
        let week = days.filter { $0.day >= from && $0.day <= satKey && $0.day <= today }
        let nights = week.compactMap { $0.totalSleepMin }.map { $0 / 60.0 }.filter { $0 > 0 }
        let hrvs = week.compactMap { $0.avgHrv }
        let rhrs = week.compactMap { $0.restingHr }.map(Double.init)
        let steps = week.filter { $0.day < today }.compactMap { $0.steps }.map(Double.init)
        func mean(_ a: [Double]) -> Double? { a.isEmpty ? nil : a.reduce(0, +) / Double(a.count) }
        let inputs = VitalityEngine.Inputs(
            chronoAge: Double(age),
            restingHR: rhrs.isEmpty ? nil : IntelligenceEngine.medianOf(rhrs),
            sleepHours: mean(nights),
            sleepConsistency: VitalityEngine.sleepConsistency(nightlyHours: nights),
            rmssd: hrvs.isEmpty ? nil : IntelligenceEngine.medianOf(hrvs),
            rmssdNorm: VitalityEngine.rmssdNorm(forAge: Double(age)),
            steps: mean(steps))
        guard let result = VitalityEngine.compute(inputs) else { return [] }
        let inputValue: [String: Double?] = [
            "rhr": inputs.restingHR, "hrv": inputs.rmssd, "sleep": inputs.sleepHours,
            "consistency": inputs.sleepConsistency, "steps": inputs.steps,
        ]
        var points = [
            MetricPoint(day: satKey, key: vitalityKey, value: result.vitality),
            MetricPoint(day: satKey, key: bodyAgeKey, value: result.bodyAge),
        ]
        for c in result.contributions {
            points.append(MetricPoint(day: satKey, key: yearsKey(c.key), value: c.years))
            if let v = inputValue[c.key] ?? nil {
                points.append(MetricPoint(day: satKey, key: inputKey(c.key), value: v))
            }
        }
        return points
    }

    /// How many past Saturdays the history fill reaches: the pace of aging reads a year of weeks.
    static let historyWeeks = 57

    /// Rows for the past Saturdays that have no stored Body Age yet, from the daily history in `days`.
    /// The recompute pass only reaches a few weeks back, so weeks from before Body Age existed are
    /// filled here once; a stored week is never recomputed, and a week too sparse to score stays empty.
    /// `ageOn` is the whole-year age on a given day, so an old week is scored at the age it was lived at.
    static func historyRows(days: [DailyMetric], stored: Set<String>, today: String,
                            ageOn: (String) -> Int) -> [MetricPoint] {
        var out: [MetricPoint] = []
        var sat = IntelligenceEngine.saturdayKey(onOrBefore: today)
        for _ in 0..<historyWeeks {
            if !stored.contains(sat) {
                out += rows(satKey: sat, days: days, age: ageOn(sat), today: today)
            }
            guard let prev = shift(sat, by: -7) else { break }
            sat = prev
        }
        return out
    }

    /// `day` ("yyyy-MM-dd") moved by `n` calendar days, in the current time zone.
    nonisolated static func shift(_ day: String, by n: Int) -> String? {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        let fmt = DateFormatter(); fmt.calendar = cal; fmt.timeZone = cal.timeZone
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd"
        guard let d = fmt.date(from: day), let moved = cal.date(byAdding: .day, value: n, to: d) else { return nil }
        return fmt.string(from: moved)
    }
}
