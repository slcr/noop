import SwiftUI
import StrandDesign
import StrandAnalytics

// The training streak and the week's quests, in the sizes Today, Workouts and the Goals page need.
// The numbers come from `GoalsSnapshot`.

/// A small ember disc: the streak's mark on every screen. It shows a flame, or the number itself with
/// `showsCount`, and from the fifth day on real fire burns round it.
struct StreakFlame: View {
    let streak: Int
    var size: CGFloat = 44
    var showsCount = false
    var burns = true

    private var lit: Bool { streak > 0 }

    var body: some View {
        ZStack {
            if lit {
                Circle().fill(LinearGradient(colors: ScoreRamp.effort.colors, startPoint: .top, endPoint: .bottom))
                Circle().fill(RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)],
                                             center: .init(x: 0.35, y: 0.2), startRadius: 0, endRadius: size * 0.6))
            } else {
                Circle().fill(NoopVisualStyle.inset)
            }
            if showsCount {
                Text(verbatim: String(streak))
                    .font(StrandFont.number(size * 0.42, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, size * 0.1)
                    .foregroundStyle(lit ? StrandPalette.onDark : StrandPalette.textTertiary)
                    .shadow(color: ScoreRamp.effort.tip.opacity(lit ? 0.8 : 0), radius: size * 0.05)
            } else {
                Image(systemName: "flame.fill")
                    .font(StrandFont.glyph(size * 0.46, weight: .semibold))
                    .foregroundStyle(lit ? StrandPalette.onDark : StrandPalette.textTertiary)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: ScoreRamp.effort.tip.opacity(lit ? 0.35 : 0), radius: size * 0.14, y: size * 0.05)
        .background { if burns { StreakFire(streak: streak, size: size) } }
        .accessibilityHidden(true)
    }
}

/// The last seven days, joined where the streak runs through.
struct StreakDays: View {
    let days: [TrainingStreak.Day]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                VStack(spacing: 6) {
                    ZStack {
                        HStack(spacing: 0) {
                            link(index > 0 && runs(days[index - 1]) && runs(day))
                            link(index < days.count - 1 && runs(day) && runs(days[index + 1]))
                        }
                        mark(day.state)
                    }
                    .frame(height: 28)
                    Text(PlanWeekdays.letter(weekday(day.key)))
                        .font(StrandFont.caption.weight(index == days.count - 1 ? .bold : .regular))
                        .foregroundStyle(index == days.count - 1 ? StrandPalette.textPrimary : StrandPalette.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(PlanWeekdays.name(weekday(day.key))))
                .accessibilityValue(Text(spoken(day.state)))
            }
        }
    }

    private func runs(_ day: TrainingStreak.Day) -> Bool { day.state != .missed && day.state != .open }

    private func link(_ on: Bool) -> some View {
        Rectangle().fill(ScoreRamp.effort.colors[1].opacity(on ? 0.45 : 0)).frame(height: 3)
    }

    @ViewBuilder private func mark(_ state: TrainingStreak.DayState) -> some View {
        switch state {
        case .trained:
            disc(ScoreRamp.effort, "checkmark")
        case .rest:
            disc(ScoreRamp.rest, "moon.fill")
        case .frozen:
            disc(ScoreRamp(tint: StrandPalette.metricCyan), "snowflake")
        case .missed:
            Circle().fill(NoopVisualStyle.inset).frame(width: 12, height: 12)
        case .open:
            Circle().fill(NoopVisualStyle.surface).frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(ScoreRamp.effort.tip,
                                               style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 4])))
        }
    }

    private func disc(_ ramp: ScoreRamp, _ symbol: String) -> some View {
        Circle()
            .fill(LinearGradient(colors: Array(ramp.colors.suffix(2)), startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 28, height: 28)
            .overlay(Image(systemName: symbol).font(StrandFont.glyph(11, weight: .bold))
                .foregroundStyle(StrandPalette.onDark))
    }

    private func weekday(_ key: String) -> Int {
        BodyAgeSnapshot.date(key).map { Calendar.current.component(.weekday, from: $0) } ?? 1
    }

    private func spoken(_ state: TrainingStreak.DayState) -> LocalizedStringKey {
        switch state {
        case .trained: return "Trained"
        case .rest: return "Rest day"
        case .frozen: return "Freeze used"
        case .missed: return "No workout"
        case .open: return "Not trained yet"
        }
    }
}

extension TrainingStreak.Result {
    /// One line on where the streak stands today.
    var status: LocalizedStringKey {
        switch days.last?.state {
        case .trained: return "Done for today."
        case .rest where current > 0: return "Rest day. Your streak waits."
        case .open where current > 0 && freezeLeft: return "This week's freeze would cover today."
        case .open where current > 0: return "Train today to keep it."
        default: return "Your next workout starts a new one."
        }
    }
}

extension WeeklyQuests.Quest {
    var title: String {
        switch kind {
        case .sleepNights: return String(localized: "Nights with \(ExerciseClock.hours((threshold ?? 0) * 60)) of sleep")
        case .stepDays: return String(localized: "Days with \(Int(threshold ?? 0).formatted()) steps")
        case .strength: return String(localized: "Strength sessions")
        case .workouts: return String(localized: "Workouts")
        case .activeMinutes: return String(localized: "Training time")
        }
    }

    var symbol: String {
        switch kind {
        case .sleepNights: return "moon.fill"
        case .stepDays: return "figure.walk"
        case .strength: return "dumbbell.fill"
        case .workouts: return "figure.run"
        case .activeMinutes: return "stopwatch.fill"
        }
    }

    var ramp: ScoreRamp {
        switch kind {
        case .sleepNights: return .rest
        case .stepDays: return ScoreRamp(tint: StrandPalette.metricCyan)
        case .strength, .workouts: return .effort
        case .activeMinutes: return .recovery
        }
    }

    /// Counts light one pip each; minutes fill a finer bar.
    var pips: Int { kind == .activeMinutes ? 14 : max(1, Int(target)) }

    var progressText: String {
        func text(_ v: Double) -> String { kind == .activeMinutes ? ExerciseClock.hours(v) : String(Int(v)) }
        return "\(text(value)) / \(text(target))"
    }
}

/// Today's card: the streak with its seven days, and the quests as three small rings.
struct StreakTodayCard: View {
    @EnvironmentObject private var repo: Repository
    @State private var snapshot: GoalsSnapshot?

    var body: some View {
        // A stack, so the load runs while there is nothing to show yet.
        VStack(spacing: 0) {
            if let snapshot, snapshot.hasTrained || !snapshot.quests.isEmpty {
                NavigationLink(value: TabRoute.goals) { card(snapshot) }
                    .buttonStyle(LiquidPressStyle())
            }
        }
        .task(id: repo.refreshSeq) { snapshot = await GoalsSnapshot.load(repo) }
    }

    private func card(_ s: GoalsSnapshot) -> some View {
        NoopCard {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    StreakFlame(streak: s.streak.current)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Streak").font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textSecondary)
                        StreakCount(count: s.streak.current, size: 22)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        ForEach(s.quests) { quest in QuestRing(quest: quest, size: 30) }
                    }
                    Image(systemName: "chevron.right").font(StrandFont.caption.weight(.semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .accessibilityHidden(true)
                }
                StreakDays(days: s.streak.days)
            }
        }
    }
}

struct StreakCount: View {
    let count: Int
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: String(count)).font(StrandFont.number(size, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(count == 1 ? "training day" : "training days")
                .font(StrandFont.rounded(max(13, size * 0.42), weight: .medium))
                .foregroundStyle(StrandPalette.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

struct QuestRing: View {
    let quest: WeeklyQuests.Quest
    var size: CGFloat = 42

    var body: some View {
        ZStack {
            MetricRing(fraction: quest.fraction, ramp: quest.ramp, stroke: size * 0.1)
            Image(systemName: quest.isDone ? "checkmark" : quest.symbol)
                .font(StrandFont.glyph(size * 0.32, weight: .bold))
                .foregroundStyle(quest.ramp.tip)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(quest.title))
        .accessibilityValue(Text(quest.progressText))
    }
}

/// The streak as a tappable chip, for screens that are about something else.
struct StreakChip: View {
    @EnvironmentObject private var repo: Repository
    @State private var streak: TrainingStreak.Result?
    @State private var showsGoals = false

    var body: some View {
        HStack(spacing: 0) {
            if let streak {
                Button { showsGoals = true } label: {
                    HStack(spacing: 6) {
                        StreakFlame(streak: streak.current, size: 24, burns: false)
                        Text(verbatim: String(streak.current)).font(StrandFont.number(17, weight: .bold))
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                    .padding(.leading, 5).padding(.trailing, 11).padding(.vertical, 5)
                    .background(NoopVisualStyle.inset, in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Streak"))
                .accessibilityValue(Text(verbatim: String(streak.current)))
            }
        }
        .task(id: repo.refreshSeq) { streak = await GoalsSnapshot.load(repo).streak }
        .sheet(isPresented: $showsGoals) { GoalsView(isSheet: true) }
    }
}
