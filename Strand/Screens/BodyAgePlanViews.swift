import SwiftUI
import StrandDesign
import StrandAnalytics

// Body Age, the part the user decides: three questions the strap cannot answer, and a plan of small weekly
// steps toward a younger number. The plan card is the same on the Body Age page and on Today.

extension BodyAgeFormat {
    /// Each input keeps the colour it has elsewhere in the app.
    static func ramp(_ key: String) -> ScoreRamp {
        switch key {
        case "rhr":      return .restingHeart
        case "hrv":      return .hrv
        case "steps":    return ScoreRamp(tint: StrandPalette.metricCyan)
        case "strength": return .effort
        case "vo2max":   return .recovery
        case "alcohol":  return ScoreRamp(tint: StrandPalette.metricRose)
        default:         return .rest
        }
    }
}

// MARK: - Questions

struct LifestyleSheet: View {
    let onSaved: () async -> Void

    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @State private var answers = LifestyleAnswers.stored().latest
    /// Weekly strength minutes in the logged workouts of the last four weeks.
    @State private var logged: Double = 0
    @State private var saving = false

    private struct Choice: Identifiable { let title: String; let value: Double; var id: Double { value } }
    // The value of a range is its middle, so nobody is scored at its edge.
    private static let strength: [Choice] = [
        .init(title: String(localized: "None"), value: 0), .init(title: String(localized: "Up to 30 min"), value: 20),
        .init(title: String(localized: "30 to 60 min"), value: 45), .init(title: String(localized: "1 to 2 hours"), value: 90),
        .init(title: String(localized: "More than 2 hours"), value: 150),
    ]
    private static let drinks: [Choice] = [
        .init(title: String(localized: "None"), value: 0), .init(title: "1–7", value: 4), .init(title: "8–14", value: 11),
        .init(title: "15–21", value: 18), .init(title: "22–35", value: 28), .init(title: String(localized: "More than 35"), value: 40),
    ]

    var body: some View {
        ScreenScaffold(title: "Three quick questions", subtitle: "Skip any you like. Your answers stay on this device.",
                       isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                question("strength", "Strength training in a usual week",
                         detail: logged >= 5 ? String(localized: "Your workouts show about \(Int(logged.rounded())) min a week.") : nil) {
                    pills(Self.strength, selected: answers.strengthMinutes, ramp: BodyAgeFormat.ramp("strength")) { answers.strengthMinutes = $0 }
                }
                question("alcohol", "Drinks in a usual week", detail: String(localized: "One drink is a small beer or a small glass of wine.")) {
                    pills(Self.drinks, selected: answers.drinksPerWeek, ramp: BodyAgeFormat.ramp("alcohol")) { answers.drinksPerWeek = $0 }
                }
                question("smoking", "Do you smoke?", detail: nil) {
                    pills(VitalityEngine.Smoking.allCases.map { Choice(title: $0.title, value: Double($0.rawValue)) },
                          selected: answers.smoking.map { Double($0.rawValue) }, ramp: BodyAgeFormat.ramp("smoking")) {
                        answers.smoking = $0.flatMap { VitalityEngine.Smoking(rawValue: Int($0)) }
                    }
                }
                NoopButton("Save", fullWidth: true) {
                    saving = true
                    Task {
                        LifestyleAnswers.save(answers, today: Repository.dayString(Date()))
                        await onSaved()
                        dismiss()
                    }
                }
                .disabled(saving)
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 480, height: 640)
        #endif
        .background(StrandPalette.surfaceBase)
        .task {
            let now = Int(Date().timeIntervalSince1970)
            logged = BodyAgeThisWeek.strengthMinutes(await repo.workoutRows(), from: now - 28 * 86_400, to: now) / 4
        }
    }

    private func question<Content: View>(_ key: String, _ title: LocalizedStringKey, detail: String?,
                                         @ViewBuilder choices: () -> Content) -> some View {
        let choices = choices()
        return NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                HStack(spacing: NoopMetrics.space2) {
                    Image(icon: BodyAgeFormat.icon(key)).font(StrandFont.glyph(16, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: BodyAgeFormat.ramp(key).colors, startPoint: .top, endPoint: .bottom))
                        .frame(width: 22).accessibilityHidden(true)
                    Text(title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                }
                if let detail {
                    Text(verbatim: detail).font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                choices
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A second tap on the chosen answer takes it back.
    private func pills(_ choices: [Choice], selected: Double?, ramp: ScoreRamp, pick: @escaping (Double?) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NoopMetrics.space2), count: 2), spacing: NoopMetrics.space2) {
            ForEach(choices) { choice in
                let on = selected == choice.value
                Button {
                    StrandHaptic.selection.play()
                    pick(on ? nil : choice.value)
                } label: {
                    Text(verbatim: choice.title)
                        .font(StrandFont.subhead.weight(on ? .semibold : .regular))
                        .foregroundStyle(on ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                        .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                        .padding(.horizontal, NoopMetrics.space3)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(on ? ramp.tip.opacity(0.18) : StrandPalette.surfaceInset))
                        .overlay(Capsule().strokeBorder(ramp.tip, lineWidth: on ? 2 : 0))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// The way in to the questions while none is answered.
struct LifestyleInvite: View {
    let action: () -> Void
    var body: some View {
        BodyAgeInvite(symbol: "dumbbell", ramp: .effort, title: "Three quick questions",
                      text: "Strength, alcohol and smoking count too.", action: action)
    }
}

/// The way in to a plan while none runs.
struct BodyAgePlanInvite: View {
    let action: () -> Void
    var body: some View {
        BodyAgeInvite(symbol: "flag", ramp: .age(.younger), title: "Get younger, week by week",
                      text: "Pick a target and see what it takes.", action: action)
    }
}

private struct BodyAgeInvite: View {
    let symbol: String
    let ramp: ScoreRamp
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            NoopCard {
                HStack(spacing: NoopMetrics.space3) {
                    Image(icon: symbol).font(StrandFont.glyph(17, weight: .semibold))
                        .foregroundStyle(ramp.tip)
                        .frame(width: 42, height: 42)
                        .background(ramp.tip.opacity(0.14), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                        Text(text).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(StrandFont.glyph(12, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(LiquidPressStyle())
    }
}

// MARK: - Plan card

/// The running plan's week on the Body Age page: one ring and one goal per habit.
struct BodyAgePlanCard: View {
    let active: ActiveBodyAgePlan
    /// This week so far, by factor key.
    let values: [String: Double]
    let today: String
    let onEdit: () -> Void

    private var over: Bool { active.isOver(on: today) }
    private var week: Int { min(active.week(on: today), active.plan.weeks) }

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Heading for \(BodyAgeFormat.years(active.target))")
                            .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                        Text(over ? "Plan complete" : "Week \(week) of \(active.plan.weeks)")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Button(over ? "New plan" : "Edit", action: onEdit)
                        .buttonStyle(.plain).font(StrandFont.body).foregroundStyle(StrandPalette.accent)
                        .frame(minHeight: 32)
                }
                PipBar(value: Double(over ? active.plan.weeks : week), range: 0...Double(active.plan.weeks), segments: 44,
                       tint: ScoreRamp.age(.younger).tip, height: 10, gradient: ScoreRamp.age(.younger).gradient)
                    .accessibilityHidden(true)
                ForEach(active.plan.steps) { step in row(step) }
            }
        }
    }

    private func row(_ step: BodyAgePlan.Step) -> some View {
        let goal = step.goal(week: week, of: active.plan.weeks), value = values[step.key]
        return HStack(spacing: 14) {
            PlanRing(step: step, goal: goal, value: value).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(BodyAgeFormat.label(step.key)).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                Text(step.to < step.from ? "At most \(BodyAgeFormat.value(step.key, goal))" : "Goal \(BodyAgeFormat.value(step.key, goal))")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: 8)
            if let value {
                Text(verbatim: BodyAgeFormat.short(step.key, value))
                    .font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension BodyAgeFormat {
    /// The number alone, where the goal beside it already names the unit.
    static func short(_ key: String, _ v: Double) -> String {
        switch key {
        case "steps": return Int(v.rounded()).formatted()
        case "strength": return String(localized: "\(Int(v.rounded())) min")
        case "alcohol": return Int(v.rounded()).formatted()
        default: return value(key, v)
        }
    }
}

/// A habit's week against its goal. Empty while there is no reading.
private struct PlanRing: View {
    let step: BodyAgePlan.Step
    let goal: Double
    let value: Double?
    var size: CGFloat = 42

    var body: some View {
        let fraction = value.map { step.progress($0, goal: goal) } ?? 0
        let ramp = BodyAgeFormat.ramp(step.key)
        ZStack {
            MetricRing(fraction: fraction, ramp: ramp, stroke: size * 0.1)
            Image(icon: fraction >= 1 ? "checkmark" : BodyAgeFormat.icon(step.key))
                .font(StrandFont.glyph(size * 0.32, weight: .bold)).foregroundStyle(ramp.tip)
        }
        .frame(width: size, height: size)
    }
}

/// The plan on Today, one line, there only while one runs. The habits with a reading show as rings.
struct BodyAgePlanTodayCard: View {
    @EnvironmentObject private var repo: Repository
    @AppStorage(ActiveBodyAgePlan.key) private var stored = Data()
    @State private var values: [String: Double] = [:]

    var body: some View {
        let today = Repository.dayString(Date())
        VStack(spacing: 0) {
            // `.task` never starts on an empty view.
            Color.clear.frame(height: 0)
            if let active = try? JSONDecoder().decode(ActiveBodyAgePlan.self, from: stored), !active.isOver(on: today) {
                NavigationLink(value: TabRoute.metric(BodyAgeWeekly.bodyAgeKey)) {
                    row(active, week: active.week(on: today))
                }
                .buttonStyle(LiquidPressStyle())
            }
        }
        // Hidden, it takes back the list spacing its empty row would add.
        .padding(.bottom, stored.isEmpty ? -NoopMetrics.space3 : 0)
        .task(id: repo.refreshSeq) { values = await BodyAgeThisWeek.load(repo) }
    }

    private func row(_ active: ActiveBodyAgePlan, week: Int) -> some View {
        NoopCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heading for \(BodyAgeFormat.years(active.target))")
                        .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    Text("Body Age plan, week \(week) of \(active.plan.weeks)")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    ForEach(active.plan.steps.filter { $0.key != "alcohol" }) { step in
                        let goal = step.goal(week: week, of: active.plan.weeks)
                        PlanRing(step: step, goal: goal, value: values[step.key], size: 30)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(BodyAgeFormat.label(step.key)))
                            .accessibilityValue(Text(verbatim: values[step.key].map {
                                "\(BodyAgeFormat.short(step.key, $0)) / \(BodyAgeFormat.short(step.key, goal))"
                            } ?? "—"))
                    }
                }
                Image(systemName: "chevron.right").font(StrandFont.caption.weight(.semibold))
                    .foregroundStyle(StrandPalette.textTertiary).accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Plan sheet

/// Pick how much younger; the weekly steps follow.
struct BodyAgePlanSheet: View {
    let bodyAge: Double
    let age: Double
    let inputs: [String: Double]
    let running: Bool
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var years: Double

    init(bodyAge: Double, age: Double, inputs: [String: Double], running: Bool, onChanged: @escaping () -> Void) {
        self.bodyAge = bodyAge; self.age = age; self.inputs = inputs; self.running = running; self.onChanged = onChanged
        _years = State(initialValue: min(1.5, Self.most(inputs, age: age)))
    }

    static let least = 0.3
    /// The furthest target offered, on the slider's own steps.
    static func most(_ inputs: [String: Double], age: Double) -> Double {
        (BodyAgePlan.reach(inputs, age: age) * 10).rounded(.down) / 10
    }

    var body: some View {
        let most = Self.most(inputs, age: age)
        let plan = BodyAgePlan.make(inputs, age: age, years: years)
        let ramp = ScoreRamp.age(.younger)
        ScreenScaffold(title: "Your plan", isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if let plan {
                    NoopCard {
                        VStack(spacing: NoopMetrics.space3) {
                            Text("Target Body Age").font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                            Text(BodyAgeFormat.years(bodyAge - years))
                                .font(StrandFont.number(56, weight: .bold))
                                .foregroundStyle(StrandPalette.textPrimary)
                                .contentTransition(.numericText())
                            Text(plan.weeks == 1 ? "\(BodyAgeFormat.years(years)) years younger in about a week"
                                                 : "\(BodyAgeFormat.years(years)) years younger in about \(plan.weeks) weeks")
                                .font(StrandFont.subhead.weight(.medium)).foregroundStyle(AgeTone.younger.text)
                            if most > Self.least {
                                PipSlider(value: $years, in: Self.least...most, step: 0.1, ramp: ramp,
                                          label: String(localized: "Years younger"), valueText: BodyAgeFormat.years(years))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    NoopCard {
                        VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                            HStack {
                                Text("What it takes").strandOverline()
                                Spacer()
                                InfoButton(title: "How the plan works", items: [
                                    .init(symbol: "arrow.up.right", title: "Small weekly steps",
                                          text: "Every habit moves the same share of its way, a little each week.", tint: ramp.tip),
                                    .init(symbol: "heart", title: "The heart follows",
                                          text: "Resting heart rate and HRV can improve with these habits. The plan does not count on it.",
                                          tint: ScoreRamp.restingHeart.tip),
                                    .init(symbol: "info.circle", title: "A wellness estimate",
                                          text: "The years come from large population studies. They are a direction, not a promise."),
                                ])
                            }
                            ForEach(plan.steps) { step in row(step) }
                        }
                    }
                    NoopButton(running ? "Replace plan" : "Start plan", fullWidth: true) {
                        ActiveBodyAgePlan.save(.start(plan, target: bodyAge - years, today: Repository.dayString(Date())))
                        onChanged(); dismiss()
                    }
                }
                if running {
                    Button { ActiveBodyAgePlan.save(nil); onChanged(); dismiss() } label: {
                        Text("End plan").font(StrandFont.headline).foregroundStyle(StrandPalette.statusCritical)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 480, height: 680)
        #endif
        .background(StrandPalette.surfaceBase)
    }

    private func row(_ step: BodyAgePlan.Step) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Image(icon: BodyAgeFormat.icon(step.key)).font(StrandFont.glyph(15, weight: .semibold))
                .foregroundStyle(BodyAgeFormat.ramp(step.key).tip).frame(width: 24).accessibilityHidden(true)
            Text(BodyAgeFormat.label(step.key)).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
            Spacer(minLength: 8)
            Text(verbatim: BodyAgeFormat.short(step.key, step.from)).foregroundStyle(StrandPalette.textTertiary)
            Image(systemName: "arrow.right").font(StrandFont.glyph(10, weight: .semibold))
                .foregroundStyle(StrandPalette.textTertiary).accessibilityLabel(Text("to"))
            Text(verbatim: BodyAgeFormat.short(step.key, step.to)).foregroundStyle(StrandPalette.textPrimary)
                .contentTransition(.numericText())
        }
        .font(StrandFont.bodyNumber)
        .accessibilityElement(children: .combine)
    }
}
