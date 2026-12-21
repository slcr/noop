import Foundation
import StrandAnalytics
import WhoopStore

/// The streak, this week's quests and the personal goals, read once and together. Every screen that shows
/// one of them loads it here, so the same number appears everywhere.
struct GoalsSnapshot: Equatable {
    var streak: TrainingStreak.Result
    var quests: [WeeklyQuests.Quest]
    var goals: [PersonalGoals.Progress]
    var hasTrained: Bool

    @MainActor
    static func load(_ repo: Repository, now: Date = Date()) async -> GoalsSnapshot {
        let calendar = Calendar.current
        let today = Repository.localDayKey(now)
        let weeks = (0...WeeklyQuests.historyWeeks).map { TrainingWeek.week(containing: now, offset: -$0, calendar: calendar) }
        let firstDay = Repository.localDayKey(weeks.last?.start ?? now)
        async let rowsRead = repo.workoutRows()
        async let stepsRead = repo.resolvedSteps(from: firstDay, to: today)
        async let weightsRead = repo.series(key: "weight", source: "apple-health", days: 30)
        let rows = await rowsRead
        let steps = Dictionary(await stepsRead.points.map { ($0.day, $0.value) }, uniquingKeysWith: { a, _ in a })
        let weights = await weightsRead.map { WeightTrend.Point(day: $0.day, kg: $0.value) }
        let sleep = Dictionary(repo.days.compactMap { day in day.totalSleepMin.flatMap { $0 > 0 ? (day.day, $0 / 60) : nil } },
                               uniquingKeysWith: { _, last in last })

        let trained = Set(rows.map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs))) })
        let charge = Dictionary(repo.days.compactMap { day in day.recovery.map { (day.day, $0) } },
                                uniquingKeysWith: { _, last in last })
        let readings = weeks.map { interval -> WeeklyQuests.Week in
            let from = Repository.localDayKey(interval.start), to = Repository.localDayKey(interval.end)
            func inside(_ values: [String: Double]) -> [Double] {
                values.filter { $0.key >= from && $0.key < to }.map(\.value)
            }
            return WeeklyQuests.Week(
                sleepHours: inside(sleep), steps: inside(steps),
                training: PersonalGoals.week(rows, from: Int(interval.start.timeIntervalSince1970),
                                             to: Int(interval.end.timeIntervalSince1970)))
        }
        return GoalsSnapshot(
            streak: TrainingStreak.evaluate(trained: trained, charge: charge, today: today,
                                            firstWeekday: calendar.firstWeekday),
            quests: WeeklyQuests.derive(current: readings[0], past: Array(readings.dropFirst())),
            goals: GoalStore.progress(week: readings[0].training,
                                      longTerm: PersonalGoals.longTerm(rows, now: now, calendar: calendar),
                                      stepsToday: steps[today], sleepHours: sleep[today],
                                      weightKg: WeightTrend.smoothed(weights).last?.kg),
            hasTrained: !trained.isEmpty)
    }
}
