import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// The Workouts screen's opening: this week in training, the weekly goal, and last week in review.
// All of it reads the same calendar weeks as the personal goals (`TrainingWeek`).

private extension Color {
    static let weights = StrandPalette.metricCyan
    static let cardio = StrandPalette.effortColor
    static let lastWeek = StrandPalette.textPrimary.opacity(0.2)
}

/// This week as seven columns of pips, one pip for a fixed slice of training time, over the shadow of the
/// same day last week. Tap a day to see only its workouts.
struct WorkoutWeekCard: View {
    let rows: [WorkoutRow]
    /// Start of the day the screen is narrowed to.
    @Binding var selectedDay: Date?

    @AppStorage(GoalStore.key(.workouts)) private var goal = 0.0
    @State private var editingGoals = false

    var body: some View {
        let now = Date()
        let week = TrainingWeek.summary(rows, containing: now)
        let last = TrainingWeek.summary(rows, containing: now, offset: -1)
        let scale = PipScale(longestDay: (week.days + last.days).map(\.minutes).max() ?? 0)
        NoopCard {
            VStack(alignment: .leading, spacing: 16) {
                header(week, last)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(zip(week.days, last.days)), id: \.0.id) { day, before in
                        dayColumn(day, before: before.minutes, scale: scale, now: now)
                    }
                }
                legend(week, scale)
                Divider().overlay(StrandPalette.hairline)
                streak(TrainingWeek.counts(rows, now: now))
            }
        }
        .sheet(isPresented: $editingGoals) { GoalsSheet {} }
    }

    private func header(_ week: TrainingWeek.Summary, _ last: TrainingWeek.Summary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week").strandOverline()
                    Text(ExerciseClock.hours(week.minutes))
                        .font(StrandFont.number(30))
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                StreakChip()
            }
            legendItem("Last week", last.minutes, .lastWeek)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func dayColumn(_ day: TrainingWeek.Day, before: Double, scale: PipScale, now: Date) -> some View {
        let calendar = Calendar.current
        let isToday = calendar.isDate(day.start, inSameDayAs: now)
        let selected = selectedDay == day.start
        let trained = day.sessions > 0
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { selectedDay = selected ? nil : day.start }
        } label: {
            VStack(spacing: 8) {
                TrainingPips(day: day, before: before, scale: scale)
                Text(PlanWeekdays.letter(calendar.component(.weekday, from: day.start)))
                    .font(StrandFont.caption.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? StrandPalette.accent
                                     : day.start > now ? StrandPalette.textTertiary : StrandPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                ZStack {
                    Circle().fill(trained ? Color.cardio.opacity(0.18) : NoopVisualStyle.inset)
                    if trained {
                        Image(systemName: "checkmark")
                            .font(StrandFont.glyph(10, weight: .bold))
                            .foregroundStyle(Color.cardio)
                    }
                }
                .frame(width: 22, height: 22)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(StrandPalette.textPrimary.opacity(selected ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Not `.disabled`: that would also fade last week's shadow behind an empty day.
        .allowsHitTesting(trained)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.start.formatted(.dateTime.weekday(.wide).locale(AppLanguage.activeLocale))))
        .accessibilityValue(trained ? Text(ExerciseClock.hours(day.minutes)) : Text("No workouts"))
        .accessibilityAddTraits(!trained ? [] : selected ? [.isButton, .isSelected] : .isButton)
    }

    private func legend(_ week: TrainingWeek.Summary, _ scale: PipScale) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                legendTotals(week)
                Spacer(minLength: 0)
                legendScale(scale)
            }
            VStack(alignment: .leading, spacing: 6) {
                legendTotals(week)
                legendScale(scale)
            }
        }
        .font(StrandFont.caption)
        .foregroundStyle(StrandPalette.textSecondary)
    }

    @ViewBuilder private func legendTotals(_ week: TrainingWeek.Summary) -> some View {
        legendItem("Weights", week.strengthMinutes, .weights)
        legendItem("Cardio", week.cardioMinutes, .cardio)
    }

    private func legendScale(_ scale: PipScale) -> some View {
        Text("1 block = \(ExerciseClock.hours(scale.minutesPerPip))").foregroundStyle(StrandPalette.textTertiary)
    }

    private func legendItem(_ label: LocalizedStringKey, _ minutes: Double, _ tint: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(tint).frame(width: 9, height: 6)
                .accessibilityHidden(true)
            Text(label)
            Text(ExerciseClock.hours(minutes)).monospacedDigit().foregroundStyle(StrandPalette.textPrimary)
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Weekly goal

    @ViewBuilder private func streak(_ counts: [Int]) -> some View {
        if let streak = StreakCalculator.weekly(counts: counts, goal: Int(goal)) {
            Button { editingGoals = true } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Group {
                                if streak.weeks > 0 {
                                    Text("\(streak.weeks) weeks on goal")
                                } else {
                                    Text("Weekly goal")
                                }
                            }
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                            status(streak)
                                .font(StrandFont.footnote)
                                .foregroundStyle(streak.isKept ? StrandPalette.statusPositive
                                                                : StrandPalette.textSecondary)
                        }
                        Spacer(minLength: 8)
                        Text(verbatim: "\(counts.first ?? 0) / \(Int(goal))")
                            .font(StrandFont.bodyNumber)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    StreakChain(counts: counts, goal: Int(goal))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edit goals")
        } else {
            HStack {
                Text("Set how many workouts you want in a week.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Set goals") { editingGoals = true }
                    .buttonStyle(.plain)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.accent)
                    .frame(minHeight: 44)
            }
        }
    }

    private func status(_ streak: StreakCalculator.WeeklyStreak) -> Text {
        if streak.isKept { return Text("Reached this week") }
        return Text("\(streak.remaining) more this week")
    }
}

/// How much training one pip stands for: the smallest round step that fits the longest day.
struct PipScale: Equatable {
    static let rows = 8
    let minutesPerPip: Double

    init(longestDay: Double) {
        let steps: [Double] = [10, 15, 20, 30, 45, 60, 90, 120]
        // A day split between weights and cardio can round up twice, hence one row of headroom.
        minutesPerPip = steps.first { longestDay / $0 <= Double(Self.rows - 1) } ?? 180
    }

    /// Any training at all lights a pip.
    func pips(_ minutes: Double) -> Int {
        minutes > 0 ? min(Self.rows, max(1, Int((minutes / minutesPerPip).rounded()))) : 0
    }
}

/// One day's pips, weights stacked under cardio, over last week's height.
private struct TrainingPips: View {
    let day: TrainingWeek.Day
    let before: Double
    let scale: PipScale

    var body: some View {
        let weights = scale.pips(day.strengthMinutes)
        let lit = weights + scale.pips(day.cardioMinutes)
        let shadow = scale.pips(before)
        VStack(spacing: 3) {
            ForEach((0..<PipScale.rows).reversed(), id: \.self) { index in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(index < weights ? Color.weights : index < lit ? Color.cardio
                          : index < shadow ? Color.lastWeek : StrandPalette.textPrimary.opacity(0.06))
                    .frame(height: 7)
            }
        }
        .frame(maxWidth: 30)
    }
}

/// The last eight weeks as rings filled by the goal, joined where the streak runs through.
private struct StreakChain: View {
    let counts: [Int]
    let goal: Int
    private static let weeks = 8

    var body: some View {
        // Oldest first, the running week last.
        let shown = (0..<Self.weeks).reversed().map { $0 < counts.count ? counts[$0] : 0 }
        HStack(spacing: 0) {
            ForEach(shown.indices, id: \.self) { i in
                if i > 0 {
                    Capsule()
                        .fill(shown[i - 1] >= goal && shown[i] >= goal ? Color.cardio
                              : StrandPalette.textPrimary.opacity(0.08))
                        .frame(height: 3)
                }
                ZStack {
                    if shown[i] >= goal {
                        Circle().fill(Color.cardio)
                        Image(systemName: "checkmark")
                            .font(StrandFont.glyph(9, weight: .bold))
                            .foregroundStyle(StrandPalette.onAccent)
                    } else {
                        MetricRing(fraction: Double(shown[i]) / Double(goal), ramp: .effort, stroke: 3)
                    }
                }
                .frame(width: 22, height: 22)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Last week in review

/// Last week's sessions and time, where the time went, and what it beat. Nothing without a session.
struct WorkoutWeekReview: View {
    let rows: [WorkoutRow]

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""

    private static let tints = [Color.cardio, StrandPalette.metricPurple, StrandPalette.metricRose,
                                StrandPalette.chargeColor]
    private static func sport(_ row: WorkoutRow) -> String { WorkoutSource.displaySport(row.classifiedSport) }

    var body: some View {
        let interval = TrainingWeek.week(containing: Date(), offset: -1)
        let week = TrainingWeek.rows(rows, in: interval)
        if !week.isEmpty {
            let time = TrainingWeek.timeBySport(week, sport: Self.sport)
            let tints = Self.tints(for: time.map(\.sport))
            let records = TrainingWeek.records(rows, in: interval, sport: Self.sport)
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Last week in review", overline: "Workouts", trailing: dates(interval))
                NoopCard {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 0) {
                            stat("Sessions", "\(week.count)")
                            stat("Time spent", ExerciseClock.hours(time.reduce(0) { $0 + $1.minutes }))
                            stat("Records", "\(records.count)")
                        }
                        SportSplit(time: time.map(\.minutes), tints: tints)
                        VStack(spacing: 10) {
                            ForEach(Array(time.enumerated()), id: \.element.id) { index, entry in
                                sportLine(entry, tint: tints[index])
                            }
                        }
                        if !records.isEmpty {
                            Divider().overlay(StrandPalette.hairline)
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Best in a year").strandOverline()
                                ForEach(records) { recordLine($0) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Strength keeps the colour weights have in the week card; the other sports take theirs in turn.
    private static func tints(for sports: [String]) -> [Color] {
        var free = tints[...]
        return sports.map { PersonalGoals.isStrength($0) ? .weights : free.popFirst() ?? StrandPalette.textTertiary }
    }

    private func dates(_ interval: DateInterval) -> String {
        // The interval ends at the next week's midnight; name the week's own last day.
        let end = interval.end.addingTimeInterval(-1)
        return (interval.start..<end).formatted(.interval.day().month(.abbreviated).locale(AppLanguage.activeLocale))
    }

    private func stat(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).strandOverline()
            Text(value).font(StrandFont.number(22)).foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func sportLine(_ entry: TrainingWeek.SportTime, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(icon: sportSymbol(entry.sport))
                .font(StrandFont.glyph(14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(SportNames.title(entry.sport)).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary).lineLimit(1)
            if entry.sessions > 1 {
                Text(String(entry.sessions) + "×").font(StrandFont.captionNumber)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: 8)
            Text(ExerciseClock.hours(entry.minutes)).font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func recordLine(_ record: TrainingWeek.Record) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "trophy.fill")
                .font(StrandFont.glyph(13, weight: .semibold))
                .foregroundStyle(StrandPalette.signalYellow)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(SportNames.title(record.sport)).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                Text(record.kind == .distance ? "Furthest" : "Longest")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: 8)
            Text(record.kind == .distance
                 ? UnitFormatter.distanceFromMeters(record.value, system: UnitPrefs.resolveDistance(
                    system: UnitSystem(rawValue: unitSystemRaw) ?? .metric, override: distanceSystemRaw))
                 : ExerciseClock.hours(record.value))
                .font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The week's time as one row of pips, coloured by sport.
private struct SportSplit: View {
    let time: [Double]
    let tints: [Color]
    private static let pips = 28

    var body: some View {
        let total = max(time.reduce(0, +), .leastNonzeroMagnitude)
        HStack(spacing: 3) {
            ForEach(0..<Self.pips, id: \.self) { pip in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(tints[owner(of: (Double(pip) + 0.5) / Double(Self.pips) * total)])
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    /// The sport whose share covers this point of the total.
    private func owner(of point: Double) -> Int {
        var reached = 0.0
        for (index, minutes) in time.enumerated() {
            reached += minutes
            if point < reached { return index }
        }
        return max(0, time.count - 1)
    }
}
