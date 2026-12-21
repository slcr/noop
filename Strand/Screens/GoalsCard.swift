import SwiftUI
import StrandDesign
import StrandAnalytics

// Personal goals: each is optional, and only the set ones are shown.

extension PersonalGoals.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .steps: return "Steps a day"
        case .sleep: return "Sleep a night"
        case .workouts: return "Workouts a week"
        case .strength: return "Strength sessions a week"
        case .activeMinutes: return "Training minutes a week"
        case .weight: return "Goal weight"
        case .workoutsMonth: return "Workouts a month"
        case .workoutsYear: return "Workouts a year"
        case .distanceYear: return "Distance a year"
        }
    }

    var symbol: String {
        switch self {
        case .steps: return "figure.walk"
        case .sleep: return "moon.fill"
        case .workouts, .workoutsMonth, .workoutsYear: return "figure.run"
        case .distanceYear: return "point.topleft.down.to.point.bottomright.curvepath"
        case .strength: return "dumbbell.fill"
        case .activeMinutes: return "stopwatch.fill"
        case .weight: return "scalemass.fill"
        }
    }

    var ramp: ScoreRamp {
        switch self {
        case .steps: return ScoreRamp(tint: StrandPalette.metricCyan)
        case .sleep: return .rest
        case .workouts, .strength, .workoutsMonth, .workoutsYear, .distanceYear: return .effort
        case .activeMinutes: return .recovery
        case .weight: return ScoreRamp(tint: NoopVisualStyle.iconBlue)
        }
    }

    /// The value a goal starts at when switched on, its step, and its range. Weight is edited on its own page.
    var editing: (start: Double, step: Double, range: ClosedRange<Double>) {
        switch self {
        case .steps: return (8000, 500, 1000...40_000)
        case .sleep: return (8, 0.25, 4...12)
        case .workouts: return (3, 1, 1...21)
        case .strength: return (2, 1, 1...14)
        case .activeMinutes: return (150, 15, 15...1500)
        case .workoutsMonth: return (12, 1, 1...90)
        case .workoutsYear: return (150, 10, 10...1000)
        case .distanceYear: return (1000, 50, 50...20_000)
        case .weight: return (0, 0, 0...0)
        }
    }

    func format(_ value: Double, system: UnitSystem) -> String {
        switch self {
        case .steps: return Int(value.rounded()).formatted()
        case .sleep: return ExerciseClock.hours(value * 60)
        case .workouts, .strength, .workoutsMonth: return String(Int(value.rounded()))
        case .workoutsYear: return Int(value.rounded()).formatted()
        case .distanceYear:
            let shown = system == .imperial ? value * UnitFormatter.milesPerKilometer : value
            return "\(Int(shown.rounded()).formatted()) \(UnitFormatter.distanceUnit(system))"
        case .activeMinutes: return ExerciseClock.hours(value)
        case .weight: return "\(WeightView.decimal(LiftFormat.display(fromKilograms: value, system: system))) \(LiftFormat.weightUnit(system))"
        }
    }
}

struct GoalsCard: View {
    let goals: [PersonalGoals.Progress]
    let onEdit: () -> Void

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Goals").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: 0)
                    Button(goals.isEmpty ? "Set goals" : "Edit", action: onEdit)
                        .buttonStyle(.plain)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.accent)
                        .frame(minHeight: 32)
                }
                if goals.isEmpty {
                    Text("Steps, sleep, workouts or weight: pick what matters to you and see it here.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(goals) { goal in row(goal) }
            }
        }
    }

    private func row(_ goal: PersonalGoals.Progress) -> some View {
        HStack(spacing: 14) {
            ZStack {
                MetricRing(fraction: goal.fraction, ramp: goal.kind.ramp, stroke: 4)
                Image(systemName: goal.isReached ? "checkmark" : goal.kind.symbol)
                    .font(StrandFont.glyph(13, weight: .bold))
                    .foregroundStyle(goal.kind.ramp.tip)
            }
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.kind.title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                caption(goal).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: 8)
            Text(verbatim: "\(goal.value.map { goal.kind.format($0, system: unitSystem) } ?? "—") / \(goal.kind.format(goal.target, system: unitSystem))")
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    /// The span the goal is counted over; for a month or a year, how it stands against a steady pace.
    private func caption(_ goal: PersonalGoals.Progress) -> Text {
        switch goal.kind.period {
        case .day: return Text("Today")
        case .weekOfYear: return Text("This week")
        case nil: return Text("7-day average")
        case let period?:
            let ahead = (goal.value ?? 0) - goal.target * PersonalGoals.elapsed(period, now: Date())
            // Counts are whole, so less than one either way is on pace.
            if goal.isReached || abs(ahead) < 1 { return Text(goal.isReached ? "Reached" : "On pace") }
            let gap = goal.kind.format(abs(ahead), system: unitSystem)
            return ahead > 0 ? Text("\(gap) ahead") : Text("\(gap) behind")
        }
    }
}

struct GoalsSheet: View {
    let onChanged: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var targets: [PersonalGoals.Kind: Double] = [:]

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    private let groups: [(title: LocalizedStringKey, kinds: [PersonalGoals.Kind])] = [
        ("Every day", [.steps, .sleep]),
        ("Every week", [.workouts, .strength, .activeMinutes]),
        ("Month and year", [.workoutsMonth, .workoutsYear, .distanceYear]),
    ]

    var body: some View {
        ScreenScaffold(title: "Goals", subtitle: "Switch on what you want to keep an eye on.",
                       isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                ForEach(groups, id: \.kinds) { group in
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        Text(group.title).strandOverline()
                        NoopCard {
                            VStack(spacing: 16) {
                                ForEach(group.kinds, id: \.self) { kind in
                                    row(kind)
                                    if kind != group.kinds.last { Divider().overlay(StrandPalette.hairline) }
                                }
                            }
                        }
                    }
                }
                Text("Your goal weight is set on the Weight page.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 480, height: 640)
        #endif
        .background(StrandPalette.surfaceBase)
        .onAppear { for kind in groups.flatMap(\.kinds) { targets[kind] = GoalStore.target(kind) } }
        .onDisappear { Task { await onChanged() } }
    }

    private func row(_ kind: PersonalGoals.Kind) -> some View {
        let target = targets[kind] ?? 0
        let editing = kind.editing
        return VStack(spacing: 10) {
            Toggle(isOn: Binding(get: { target > 0 }, set: { set(kind, $0 ? editing.start : 0) })) {
                Label { Text(kind.title) } icon: {
                    Image(systemName: kind.symbol).foregroundStyle(kind.ramp.tip)
                }
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            }
            .toggleStyle(.switch)
            .tint(StrandPalette.accent)
            if target > 0 {
                Stepper(value: Binding(get: { target }, set: { set(kind, $0) }),
                        in: editing.range, step: editing.step) {
                    Text(kind.format(target, system: UnitSystem(rawValue: unitSystemRaw) ?? .metric))
                        .font(StrandFont.bodyNumber)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
            }
        }
    }

    private func set(_ kind: PersonalGoals.Kind, _ value: Double) {
        targets[kind] = value
        GoalStore.set(value, for: kind)
    }
}
