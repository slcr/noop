import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// A month at a glance: every day's Charge, Effort and Rest as rings, which days had a workout and which are
// planned, and the personal goals above it.

struct CalendarView: View {
    @EnvironmentObject private var repo: Repository

    @State private var month = CalendarMonth.start(of: Date())
    @State private var rest: [String: Double] = [:]
    @State private var workouts: [String: [WorkoutRow]] = [:]
    @State private var programs: [LiftProgramRow] = []
    @State private var goals: [PersonalGoals.Progress] = []
    @State private var editingGoals = false
    @State private var opened: OpenedDay?

    private struct OpenedDay: Identifiable {
        let date: Date
        var id: Date { date }
    }

    var body: some View {
        let byDay = Dictionary(repo.days.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        ScreenScaffold(title: "Calendar", onRefresh: { await load() }, topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                GoalsCard(goals: goals) { editingGoals = true }
                monthCard(byDay)
                legend
            }
        }
        .task(id: repo.refreshSeq) { await load() }
        .sheet(isPresented: $editingGoals) { GoalsSheet { await load() } }
        .sheet(item: $opened) { day in
            let key = Repository.localDayKey(day.date)
            CalendarDaySheet(date: day.date, metric: byDay[key], rest: rest[key],
                             workouts: workouts[key] ?? [], planned: planned(on: day.date))
        }
    }

    // MARK: - The month

    private func monthCard(_ byDay: [String: DailyMetric]) -> some View {
        let today = CalendarMonth.calendar.startOfDay(for: Date())
        return NoopCard {
            VStack(spacing: 14) {
                HStack {
                    step("chevron.left", by: -1, label: "Previous month")
                    Spacer()
                    Text(month.formatted(.dateTime.month(.wide).year().locale(AppLanguage.activeLocale)))
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    step("chevron.right", by: 1, label: "Next month")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                    ForEach(PlanWeekdays.ordered(), id: \.self) { day in
                        Text(PlanWeekdays.letter(day))
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .accessibilityHidden(true)
                    }
                    ForEach(Array(CalendarMonth.cells(month).enumerated()), id: \.offset) { _, date in
                        if let date {
                            cell(date, metric: byDay[Repository.localDayKey(date)], today: today)
                        } else {
                            Color.clear.frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func step(_ symbol: String, by offset: Int, label: LocalizedStringKey) -> some View {
        Button {
            month = CalendarMonth.calendar.date(byAdding: .month, value: offset, to: month) ?? month
        } label: {
            Image(systemName: symbol)
                .font(StrandFont.glyph(14, weight: .semibold))
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func cell(_ date: Date, metric: DailyMetric?, today: Date) -> some View {
        let key = Repository.localDayKey(date)
        let isToday = date == today
        let trained = !(workouts[key] ?? []).isEmpty
        let isPlanned = !planned(on: date).isEmpty
        return Button { opened = OpenedDay(date: date) } label: {
            VStack(spacing: 4) {
                ZStack {
                    if date <= today {
                        DayRings(charge: metric?.recovery, effort: metric?.strain, rest: rest[key])
                    }
                    Text(verbatim: "\(CalendarMonth.calendar.component(.day, from: date))")
                        .font(StrandFont.caption.weight(isToday ? .bold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isToday ? StrandPalette.accent
                                         : date > today ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                }
                .frame(width: 42, height: 42)
                ZStack {
                    if trained {
                        Circle().fill(StrandPalette.effortColor)
                    } else if isPlanned {
                        Circle().strokeBorder(StrandPalette.effortColor, lineWidth: 1.5)
                    }
                }
                .frame(width: 7, height: 7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date.formatted(.dateTime.day().month(.wide).locale(AppLanguage.activeLocale))))
        .accessibilityValue(Text(accessibilityValue(metric, rest: rest[key], trained: trained, planned: isPlanned)))
        .accessibilityAddTraits(.isButton)
    }

    private func accessibilityValue(_ metric: DailyMetric?, rest: Double?, trained: Bool, planned: Bool) -> String {
        var parts: [String] = []
        if let charge = metric?.recovery { parts.append("\(String(localized: "Charge")) \(Int(charge.rounded()))") }
        if let effort = metric?.strain { parts.append("\(String(localized: "Effort")) \(Int(effort.rounded()))") }
        if let rest { parts.append("\(String(localized: "Rest")) \(Int(rest.rounded()))") }
        if trained { parts.append(String(localized: "Workout")) }
        if planned { parts.append(String(localized: "Workout planned")) }
        return parts.isEmpty ? String(localized: "No data") : parts.joined(separator: ", ")
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12, alignment: .leading)],
                  alignment: .leading, spacing: 8) {
            key("Charge", Circle().strokeBorder(ScoreRamp.recovery.tip, lineWidth: 2.5))
            key("Effort", Circle().strokeBorder(ScoreRamp.effort.tip, lineWidth: 2.5))
            key("Rest", Circle().strokeBorder(ScoreRamp.rest.tip, lineWidth: 2.5))
            key("Workout", Circle().fill(StrandPalette.effortColor))
            key("Workout planned", Circle().strokeBorder(StrandPalette.effortColor, lineWidth: 1.5))
        }
    }

    private func key(_ label: LocalizedStringKey, _ mark: some View) -> some View {
        HStack(spacing: 6) {
            mark.frame(width: 10, height: 10)
            Text(label).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
        }
    }

    /// Programs planned for a day. The plan only looks ahead: a past day shows what happened instead.
    private func planned(on date: Date) -> [LiftProgramRow] {
        guard date >= CalendarMonth.calendar.startOfDay(for: Date()) else { return [] }
        let weekday = CalendarMonth.calendar.component(.weekday, from: date)
        return programs.filter { $0.isPlanned(onWeekday: weekday) }
    }

    private func load() async {
        async let restSeries = repo.exploreSeries(key: "sleep_performance", source: "my-whoop")
        async let rows = repo.workoutRows()
        let today = Repository.logicalDayKey(Date())
        let from = Repository.localDayKey(Date().addingTimeInterval(-3 * 86_400))
        async let steps = repo.resolvedSteps(from: from, to: today)
        async let weights = repo.series(key: "weight", source: "apple-health", days: 30)
        rest = Dictionary(await restSeries.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
        let all = await rows
        workouts = Dictionary(grouping: all) {
            Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs)))
        }
        if let store = await repo.storeHandle() {
            programs = (try? await store.liftPrograms(deviceId: repo.deviceId)) ?? []
        }
        let week = CalendarMonth.calendar.dateInterval(of: .weekOfYear, for: Date())
        let counts = PersonalGoals.week(all, from: Int(week?.start.timeIntervalSince1970 ?? 0),
                                        to: Int(week?.end.timeIntervalSince1970 ?? 0))
        let weightPoints = await weights.map { WeightTrend.Point(day: $0.day, kg: $0.value) }
        goals = GoalStore.progress(
            week: counts,
            stepsToday: await steps.values.first { $0.day == today }?.value,
            sleepHours: repo.days.first { $0.day == today }?.totalSleepMin.map { $0 / 60 },
            weightKg: WeightTrend.smoothed(weightPoints).last?.kg)
    }
}

/// Month arithmetic, apart from the view so it can be tested.
enum CalendarMonth {
    static var calendar: Calendar { .current }

    static func start(of date: Date, _ calendar: Calendar = calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    /// The month's days with nil for the empty cells before the first, so the grid's columns are weekdays.
    static func cells(_ month: Date, _ calendar: Calendar = calendar) -> [Date?] {
        let first = start(of: month, calendar)
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 0
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead)
            + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first) }
    }
}

/// Charge, Effort and Rest as three rings, outside in. A missing score leaves only its track.
struct DayRings: View {
    let charge: Double?
    let effort: Double?
    let rest: Double?
    var stroke: CGFloat = 3

    var body: some View {
        ZStack {
            MetricRing(fraction: charge.map { $0 / 100 }, ramp: .recovery, stroke: stroke)
            MetricRing(fraction: effort.map { $0 / 100 }, ramp: .effort, stroke: stroke).padding(stroke + 1)
            MetricRing(fraction: rest.map { $0 / 100 }, ramp: .rest, stroke: stroke).padding((stroke + 1) * 2)
        }
    }
}

/// One day opened from the calendar.
struct CalendarDaySheet: View {
    let date: Date
    let metric: DailyMetric?
    let rest: Double?
    let workouts: [WorkoutRow]
    let planned: [LiftProgramRow]

    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue

    var body: some View {
        ScreenScaffold(title: "\(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(AppLanguage.activeLocale)))",
                       isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                NoopCard {
                    HStack(spacing: 20) {
                        DayRings(charge: metric?.recovery, effort: metric?.strain, rest: rest, stroke: 10)
                            .frame(width: 120, height: 120)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 10) {
                            value("Charge", metric?.recovery.map { "\(Int($0.rounded())) %" }, ScoreRamp.recovery.tip)
                            value("Effort", metric?.strain.map {
                                UnitFormatter.effortDisplay($0, scale: EffortScale(rawValue: effortScaleRaw) ?? .hundred)
                            }, ScoreRamp.effort.tip)
                            value("Rest", rest.map { "\(Int($0.rounded())) %" }, ScoreRamp.rest.tip)
                            if let minutes = metric?.totalSleepMin {
                                value("Asleep", ExerciseClock.hours(minutes), StrandPalette.textTertiary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                if !workouts.isEmpty {
                    section("Workouts") {
                        ForEach(workouts.sorted { $0.startTs < $1.startTs }, id: \.startTs) { row in
                            line(symbol: sportSymbol(row.classifiedSport),
                                 title: WorkoutSource.displaySport(row.classifiedSport),
                                 detail: detail(row))
                        }
                    }
                }
                if !planned.isEmpty {
                    section("Planned") {
                        ForEach(planned, id: \.id) { program in
                            line(symbol: "dumbbell.fill", title: program.name, detail: nil)
                        }
                    }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 460, height: 560)
        #endif
        .background(StrandPalette.surfaceBase)
    }

    private func value(_ label: LocalizedStringKey, _ text: String?, _ tint: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(label).font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 8)
            Text(text ?? "—").font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func section<Content: View>(_ title: LocalizedStringKey,
                                        @ViewBuilder _ content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            Text(title).strandOverline()
            NoopCard { VStack(alignment: .leading, spacing: 14) { content() } }
        }
    }

    private func line(symbol: String, title: String, detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(icon: symbol)
                .font(StrandFont.glyph(16, weight: .semibold))
                .foregroundStyle(StrandPalette.effortColor)
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
            Spacer(minLength: 8)
            if let detail {
                Text(detail).font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func detail(_ row: WorkoutRow) -> String {
        let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
            .formatted(date: .omitted, time: .shortened)
        return "\(start) · \(ExerciseClock.hours((row.durationS ?? Double(row.endTs - row.startTs)) / 60))"
    }
}

/// "45 min", "1 h 20 min" in the app's language.
enum ExerciseClock {
    static func hours(_ minutes: Double) -> String {
        let f = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = AppLanguage.activeLocale
        f.calendar = calendar
        f.unitsStyle = .abbreviated
        f.allowedUnits = [.hour, .minute]
        return f.string(from: max(0, minutes.rounded()) * 60) ?? "—"
    }
}
