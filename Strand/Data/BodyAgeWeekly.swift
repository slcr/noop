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
    /// The factors the strap measures every week. Trends are fitted on these alone.
    static let strapKeys = ["rhr", "hrv", "sleep", "consistency", "steps"]
    /// Factors a week may or may not have: cardio fitness needs a waist, the rest an answer.
    static let optionalKeys = ["vo2max", "strength", "alcohol", "smoking"]
    /// The factors in display order. VitalityEngine contribution keys.
    static let factorKeys = strapKeys + optionalKeys
    nonisolated static func yearsKey(_ factor: String) -> String { "body_age_f_\(factor)" }
    nonisolated static func inputKey(_ factor: String) -> String { "body_age_in_\(factor)" }

    /// The days a week needs of a measurement before it counts, so one day never stands for a week. The
    /// same floor Fitness Age has.
    static let minDays = FitnessAgeEngine.minCoverageDays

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

    /// What a week can be scored on beyond the strap's days.
    struct Extras {
        var answers = LifestyleAnswers()
        /// The week's estimated VO₂max and the sex it was estimated for. Only a waist-based estimate
        /// belongs here: without a waist the estimate is resting heart rate in other units.
        var fitness: (vo2max: Double, sex: String)?
    }

    /// `previous` as it would read had that week been scored on the same factors as the later one, so a
    /// newly answered question never shows up as a change in the body.
    static func comparable(previous: Double, years: [String: Double], with latest: [String: Double]) -> Double {
        guard !years.isEmpty, !latest.isEmpty else { return previous }
        let gone = years.filter { latest[$0.key] == nil }.values.reduce(0, +)
        let new = latest.filter { years[$0.key] == nil }.values.reduce(0, +)
        return previous - gone + new
    }

    /// The change to a stored week when questions become answered or are taken back: its headline moved by
    /// exactly the shares that come and go. The strap's part is left as it was scored.
    static func adjusted(_ week: BodyAgeHistory.Week, answers: LifestyleAnswers) -> (rows: [MetricPoint], drop: [String]) {
        guard !week.years.isEmpty else { return ([], []) }
        let inputs = VitalityEngine.Inputs(chronoAge: 0, strengthMinutes: answers.strengthMinutes,
                                           drinksPerWeek: answers.drinksPerWeek, smoking: answers.smoking)
        let values = ["strength": answers.strengthMinutes, "alcohol": answers.drinksPerWeek,
                      "smoking": answers.smoking.map { Double($0.rawValue) }]
        let shares = Dictionary(uniqueKeysWithValues: VitalityEngine.contributions(inputs).map { ($0.key, $0.years) })
        var rows: [MetricPoint] = [], drop: [String] = [], moved = 0.0
        for key in VitalityEngine.answeredKeys.sorted() {
            let before = week.years[key], after = shares[key]
            guard before != after else { continue }
            moved += (after ?? 0) - (before ?? 0)
            if let after, let value = values[key] ?? nil {
                rows.append(MetricPoint(day: week.day, key: yearsKey(key), value: after))
                rows.append(MetricPoint(day: week.day, key: inputKey(key), value: value))
            } else {
                drop += [yearsKey(key), inputKey(key)]
            }
        }
        guard !rows.isEmpty || !drop.isEmpty else { return ([], []) }
        let age = min(VitalityEngine.maxBodyAge, max(VitalityEngine.minBodyAge, week.bodyAge + moved))
        rows.append(MetricPoint(day: week.day, key: bodyAgeKey, value: age))
        if let vitality = week.vitality {
            rows.append(MetricPoint(day: week.day, key: vitalityKey,
                                    value: min(100, max(0, vitality - (age - week.bodyAge) * VitalityEngine.vitalityPerYear))))
        }
        return (rows, drop)
    }

    /// Every key a week is stored under.
    static var allKeys: [String] { [bodyAgeKey, vitalityKey] + factorKeys.flatMap { [yearsKey($0), inputKey($0)] } }

    /// The Saturdays among `saturdays` that have days but too few of them to be scored, so a value stored
    /// for one by an earlier version has to go. A week without any day is left alone: nothing speaks
    /// against its value.
    static func thinWeeks(_ saturdays: [String], days: [DailyMetric], scored points: [MetricPoint]) -> [String] {
        let scored = Set(points.map(\.day))
        return saturdays.filter { sat in
            guard !scored.contains(sat), let from = shift(sat, by: -6) else { return false }
            return days.contains { $0.day >= from && $0.day <= sat }
        }
    }

    /// The metric rows for one Saturday, or empty when fewer than `VitalityEngine.minFactors` inputs
    /// have `minDays` days in its window. `days` may hold any range; only the Sunday→Saturday window is read, and
    /// steps only from days before `today`.
    static func rows(satKey: String, days: [DailyMetric], age: Int, today: String,
                     extras: Extras = Extras()) -> [MetricPoint] {
        guard age > 0, let from = shift(satKey, by: -6) else { return [] }
        let week = days.filter { $0.day >= from && $0.day <= satKey && $0.day <= today }
        func enough(_ values: [Double]) -> [Double] { values.count >= minDays ? values : [] }
        let nights = enough(week.compactMap { $0.totalSleepMin }.map { $0 / 60.0 }.filter { $0 > 0 })
        let hrvs = enough(week.compactMap { $0.avgHrv })
        let rhrs = enough(week.compactMap { $0.restingHr }.map(Double.init))
        let steps = enough(week.filter { $0.day < today }.compactMap { $0.steps }.map(Double.init))
        func mean(_ a: [Double]) -> Double? { a.isEmpty ? nil : a.reduce(0, +) / Double(a.count) }
        let rhr = rhrs.isEmpty ? nil : IntelligenceEngine.medianOf(rhrs)
        let fitness = rhr == nil ? nil : extras.fitness
        let inputs = VitalityEngine.Inputs(
            chronoAge: Double(age),
            restingHR: rhr,
            vo2max: fitness?.vo2max,
            expectedVO2max: fitness.map {
                FitnessAgeEngine.expectedVO2max(age: Double(age), sex: $0.sex, restingHR: rhr ?? 0)
            },
            sleepHours: mean(nights),
            sleepConsistency: VitalityEngine.sleepConsistency(nightlyHours: nights),
            rmssd: hrvs.isEmpty ? nil : IntelligenceEngine.medianOf(hrvs),
            rmssdNorm: VitalityEngine.rmssdNorm(forAge: Double(age)),
            steps: mean(steps),
            strengthMinutes: extras.answers.strengthMinutes,
            drinksPerWeek: extras.answers.drinksPerWeek,
            smoking: extras.answers.smoking)
        guard let result = VitalityEngine.compute(inputs) else { return [] }
        let inputValue: [String: Double?] = [
            "rhr": inputs.restingHR, "hrv": inputs.rmssd, "sleep": inputs.sleepHours,
            "consistency": inputs.sleepConsistency, "steps": inputs.steps,
            "vo2max": inputs.vo2max, "strength": inputs.strengthMinutes, "alcohol": inputs.drinksPerWeek,
            "smoking": inputs.smoking.map { Double($0.rawValue) },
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
                            extrasOn: (String) -> Extras = { _ in Extras() },
                            ageOn: (String) -> Int) -> [MetricPoint] {
        var out: [MetricPoint] = []
        var sat = IntelligenceEngine.saturdayKey(onOrBefore: today)
        for _ in 0..<historyWeeks {
            if !stored.contains(sat) {
                out += rows(satKey: sat, days: days, age: ageOn(sat), today: today, extras: extrasOn(sat))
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
