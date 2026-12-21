import Foundation
import StrandAnalytics

/// Every stored weekly Body Age row with its factor breakdown, oldest first. Read back from the same
/// rows the Trends card reads (`BodyAgeWeekly`), so the Body Age page never recomputes a week.
struct BodyAgeHistory: Equatable {
    struct Week: Equatable, Identifiable {
        /// The Saturday the week is keyed to ("yyyy-MM-dd").
        let day: String
        let date: Date
        let bodyAge: Double
        /// Years each factor adds (positive) or takes off, by factor key.
        let years: [String: Double]
        /// Each factor's 7-day input value, by factor key.
        let inputs: [String: Double]
        /// The week's stored Vitality (0–100, 50 = typical for your age).
        var vitality: Double? = nil
        var id: String { day }
    }

    let weeks: [Week]

    var latest: Week? { weeks.last }

    /// The week right before the latest one, when it is stored.
    var previous: Week? {
        guard let latest, let day = BodyAgeWeekly.shift(latest.day, by: -7) else { return nil }
        return weeks.last { $0.day == day }
    }

    /// The week before's Body Age on the latest week's factors: what a week-to-week change is measured from.
    @MainActor var previousAge: Double? {
        guard let latest, let previous else { return nil }
        return BodyAgeWeekly.comparable(previous: previous.bodyAge, years: previous.years, with: latest.years)
    }

    @MainActor
    static func load(_ repo: Repository) async -> BodyAgeHistory {
        let span = BodyAgeWeekly.historyWeeks * 7 + 14
        func series(_ key: String) async -> [String: Double] {
            let rows = await repo.exploreSeries(key: key, source: "my-whoop", days: span)
            return Dictionary(rows.map { ($0.day, $0.value) }, uniquingKeysWith: { _, new in new })
        }
        let ages = await repo.exploreSeries(key: BodyAgeWeekly.bodyAgeKey, source: "my-whoop", days: span)
        var years: [String: [String: Double]] = [:], inputs: [String: [String: Double]] = [:]
        for key in BodyAgeWeekly.factorKeys {
            years[key] = await series(BodyAgeWeekly.yearsKey(key))
            inputs[key] = await series(BodyAgeWeekly.inputKey(key))
        }
        let vitality = await series(BodyAgeWeekly.vitalityKey)
        let weeks: [Week] = ages.sorted { $0.day < $1.day }.compactMap { row in
            guard let date = BodyAgeSnapshot.date(row.day) else { return nil }
            var y: [String: Double] = [:], i: [String: Double] = [:]
            for key in BodyAgeWeekly.factorKeys {
                if let v = years[key]?[row.day] { y[key] = v }
                if let v = inputs[key]?[row.day] { i[key] = v }
            }
            return Week(day: row.day, date: date, bodyAge: row.value, years: y, inputs: i,
                        vitality: vitality[row.day])
        }
        return BodyAgeHistory(weeks: weeks)
    }

    /// The weekly offsets the pace of aging is fitted on. Only the strap's factors the latest week was
    /// scored on are summed (an answer changes in one step, which is no trend), and only weeks that have all of them count: a week scored without steps sits lower
    /// or higher for that reason alone, and would read as a trend that never happened.
    @MainActor var paceWeeks: [BodyAgeOutlook.WeekOffset] {
        guard let latest else { return [] }
        let keys = Set(latest.years.keys).intersection(BodyAgeWeekly.strapKeys)
        guard keys.count >= VitalityEngine.minFactors else { return [] }
        return weeks.compactMap { week in
            guard keys.isSubset(of: week.years.keys) else { return nil }
            let offset = keys.reduce(0) { $0 + (week.years[$1] ?? 0) }
            return BodyAgeOutlook.WeekOffset(day: Int((week.date.timeIntervalSince1970 / 86_400).rounded()),
                                             offset: offset)
        }
    }
}

/// "What if" on the Body Age page: change one of the latest week's inputs and price it with the same
/// engine that scored the week.
enum BodyAgeWhatIf {
    /// The slider range and step for a factor's input, in the stored unit (bpm, ms, hours, 0–1, steps).
    static func range(_ key: String) -> (range: ClosedRange<Double>, step: Double)? {
        switch key {
        case "rhr":         return (40...100, 1)
        case "hrv":         return (10...150, 1)
        case "sleep":       return (4...10, 0.25)
        case "consistency": return (0.3...1, 0.01)
        case "steps":       return (0...16_000, 500)
        case "strength":    return (0...120, 10)
        case "alcohol":     return (0...40, 1)
        default:            return nil
        }
    }

    /// The factors that can be changed: scored in `week`, with a stored input and a known range.
    @MainActor static func keys(_ week: BodyAgeHistory.Week) -> [String] {
        BodyAgeWeekly.factorKeys.filter { week.years[$0] != nil && week.inputs[$0] != nil && range($0) != nil }
    }

    static func inputs(_ values: [String: Double], age: Double) -> VitalityEngine.Inputs {
        VitalityEngine.Inputs(chronoAge: age, restingHR: values["rhr"], sleepHours: values["sleep"],
                              sleepConsistency: values["consistency"], rmssd: values["hrv"],
                              rmssdNorm: VitalityEngine.rmssdNorm(forAge: age), steps: values["steps"],
                              strengthMinutes: values["strength"], drinksPerWeek: values["alcohol"])
    }

    /// Years each changed factor would add (positive) or take off against the stored week, by key.
    @MainActor static func changes(_ week: BodyAgeHistory.Week, age: Double, overrides: [String: Double]) -> [String: Double] {
        let allowed = Set(keys(week))
        var out: [String: Double] = [:]
        for (key, value) in overrides where allowed.contains(key) {
            guard let stored = week.inputs[key], value != stored else { continue }
            let before = VitalityEngine.offsetYears(inputs([key: stored], age: age), factors: [key])
            let after = VitalityEngine.offsetYears(inputs([key: value], age: age), factors: [key])
            out[key] = after - before
        }
        return out
    }

    /// Body Age with `overrides` applied: the stored value moved by the priced changes, inside the
    /// engine's clamp.
    @MainActor static func bodyAge(_ week: BodyAgeHistory.Week, age: Double, overrides: [String: Double]) -> Double {
        let delta = changes(week, age: age, overrides: overrides).values.reduce(0, +)
        return min(VitalityEngine.maxBodyAge, max(VitalityEngine.minBodyAge, week.bodyAge + delta))
    }
}
