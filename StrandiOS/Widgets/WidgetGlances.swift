#if os(iOS)
import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore

/// Builds the sleep, steps and vitals details for the widgets from the same resolvers the app's own
/// screens read, so a widget cannot disagree with the page behind it.
@MainActor
enum WidgetGlances {
    struct Glances {
        var sleep: SleepGlance?
        var steps: StepsGlance?
        var vitals: VitalsGlance?
    }

    /// The history reads run once per data change, not once per publish.
    private static var cache: (key: String, glances: Glances)?

    static func current(repo: Repository, now: Date) async -> Glances {
        let d = UserDefaults.standard
        let goal = GoalStore.target(.steps)
        let key = [
            "\(repo.refreshSeq)", Repository.localDayKey(now), BodyVitalSigns.logicalDayKey(now), "\(goal)",
            d.string(forKey: UnitPrefs.systemKey) ?? "", d.string(forKey: UnitPrefs.temperatureKey) ?? "",
            d.string(forKey: UnitPrefs.skinTempDisplayKey) ?? "", "\(PuffinExperiment.spo2CandidateDisplayEnabled)",
            AppLanguage.activeLocale.identifier,
        ].joined(separator: "|")
        if let cache, cache.key == key { return cache.glances }
        async let sleep = sleep(repo: repo)
        async let steps = steps(repo: repo, now: now, goal: goal)
        async let vitals = vitals(repo: repo, now: now)
        let glances = await Glances(sleep: sleep, steps: steps, vitals: vitals)
        cache = (key, glances)
        return glances
    }

    private static func sleep(repo: Repository) async -> SleepGlance? {
        let sessions = await repo.allSleepSessions()
        let habitual = await repo.habitualMidsleepSec()
        let nights = SleepModel.navDays(navSessions: sessions.isEmpty ? repo.sleeps : sessions)
        guard let night = SleepModel.decodedNight(at: 0, navDays: nights, habitualMidsleepSec: habitual,
                                                  motionByStart: [:]) else { return nil }
        let wake = Date(timeIntervalSince1970: TimeInterval(night.session.endTs))
        let day = WidgetSnapshot.localDayNumber(wake)
        let segments = Hypnogram.displaySmoothed(night.realSegments ?? [], minDuration: 300).map {
            SleepGlance.Segment(stage: $0.stage.rawValue, start: Int($0.start), end: Int($0.end))
        }
        var week = repo.days.suffix(10).compactMap { row -> DayValue? in
            guard let minutes = row.totalSleepMin, minutes > 0, let number = dayNumber(row.day) else { return nil }
            return DayValue(day: number, value: Int(minutes.rounded()))
        }
        // The headline and its bar are the same night, so they show the same figure.
        week.removeAll { $0.day == day }
        week.append(DayValue(day: day, value: Int(night.stages.asleep.rounded())))
        let need = repo.importedSleep[Repository.localDayKey(wake)]?.needMin ?? SleepModel.debtNeedMin(days: repo.days)
        return SleepGlance(
            day: day, bed: night.onsetDate, wake: wake,
            asleepMin: Int(night.stages.asleep.rounded()), needMin: Int(need.rounded()),
            deepMin: Int(night.stages.deep.rounded()), remMin: Int(night.stages.rem.rounded()),
            lightMin: Int(night.stages.light.rounded()), awakeMin: Int(night.stages.awake.rounded()),
            segments: segments, nights: week)
    }

    private static func steps(repo: Repository, now: Date, goal: Double) async -> StepsGlance? {
        let from = Calendar.current.date(byAdding: .day, value: -6, to: now) ?? now
        let today = Repository.localDayKey(now)
        let points = await repo.resolvedSteps(from: Repository.localDayKey(from), to: today).points
        guard !points.isEmpty else { return nil }
        let source: StepsGlance.Source? = points.last { $0.day == today }.map {
            $0.sourceKey == "steps_est" ? .estimate : $0.source == Repository.appleHealthSource ? .phone : .strap
        }
        return StepsGlance(
            counts: points.compactMap { point in
                dayNumber(point.day).map { DayValue(day: $0, value: Int(point.value.rounded())) }
            },
            goal: goal > 0 ? Int(goal.rounded()) : nil, source: source)
    }

    private static func vitals(repo: Repository, now: Date) async -> VitalsGlance? {
        let d = UserDefaults.standard
        let overCounts = await repo.exploreSeries(key: "hrv_rr_overcount", source: "my-whoop", days: 14)
        let candidates = PuffinExperiment.spo2CandidateDisplayEnabled
            ? await repo.exploreSeries(key: "spo2_candidate", source: "my-whoop", days: 14) : []
        let rows = repo.vitalMetricRows
        let unit = UnitPrefs.resolveTemperature(
            system: UnitSystem(rawValue: d.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric,
            override: d.string(forKey: UnitPrefs.temperatureKey) ?? "")
        let preferred = SkinTempDisplay.Kind(rawValue: d.string(forKey: UnitPrefs.skinTempDisplayKey) ?? "") ?? .absolute
        let readings = await Task.detached(priority: .utility) {
            BodyVitalSigns.readings(
                sourceRows: rows, temperatureUnit: unit, now: now,
                spo2CandidateByDay: Dictionary(candidates.map { ($0.day, $0.value) }, uniquingKeysWith: { a, _ in a }),
                hrvOverCountByDay: Dictionary(overCounts.map { ($0.day, $0.value) }, uniquingKeysWith: { a, _ in a }),
                skinTempPreferred: preferred)
        }.value
        let vitals = BodyVitalReading.recoveryVitals(readings)
        guard let day = vitals.compactMap(\.day).max().flatMap(dayNumber) else { return nil }
        return VitalsGlance(day: day, readings: vitals.compactMap(\.rangeItem).map { item in
            .init(key: item.id, title: item.title, symbol: item.symbol, number: item.number, unit: item.unit,
                  value: item.value, lower: item.range?.lowerBound, upper: item.range?.upperBound,
                  note: item.note)
        })
    }

    /// Stored day keys name local calendar days.
    private static func dayNumber(_ key: String) -> Int? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
            .map { WidgetSnapshot.localDayNumber($0) }
    }
}
#endif
