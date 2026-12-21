import SwiftUI
import StrandDesign
import StrandAnalytics

// Weight over time, read from Apple Health (a smart scale writes there on its own). Nothing is typed here
// except the goal.

struct WeightView: View {
    @EnvironmentObject private var repo: Repository

    private enum Span: Int, CaseIterable { case month = 31, quarter = 92, year = 366, all = 0 }
    @State private var span: Span = .quarter
    @State private var weights: [WeightTrend.Point] = []
    @State private var bodyFat: [(day: String, value: Double)] = []
    @State private var loaded = false
    @State private var goalText = ""
    @FocusState private var focused: Field?
    private enum Field: Hashable { case goal }
    private var editingGoal: Bool { focused == .goal }
    @AppStorage(GoalStore.key(.weight)) private var goalKg = 0.0

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    private var cutoff: String {
        span == .all ? "" : Repository.localDayKey(Date().addingTimeInterval(-Double(span.rawValue) * 86_400))
    }

    var body: some View {
        ScreenScaffold(title: "Weight", onRefresh: { await load() }, topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if weights.isEmpty {
                    if loaded {
                        DataPendingNote(title: "No weight yet",
                                        message: "NOOP reads your weight from Apple Health. Check that your scale's app writes there, and that NOOP may read it under Apple Health.",
                                        symbol: "scalemass.fill")
                    }
                } else {
                    headline
                    SegmentedPillControl(Span.allCases, selection: $span,
                                         adaptsToAvailableWidth: true, fillsAvailableWidth: true) { span in
                        switch span {
                        case .month: return String(localized: "Month")
                        case .quarter: return String(localized: "3 months")
                        case .year: return String(localized: "Year")
                        case .all: return String(localized: "All")
                        }
                    }
                    chart
                    if !bodyFat.isEmpty { fatChart }
                }
                goalCard
            }
        }
        .keyboardDoneToolbar($focused)
        .task(id: repo.refreshSeq) { await load() }
    }

    private var headline: some View {
        let smooth = WeightTrend.smoothed(weights)
        return NoopCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Latest").strandOverline()
                        Text(unit(display(weights[weights.count - 1].kg)))
                            .font(StrandFont.number(34))
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text(Self.date(weights[weights.count - 1].day)?
                            .formatted(.dateTime.day().month().year().locale(AppLanguage.activeLocale)) ?? "")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("7-day average").strandOverline()
                        Text(unit(display(smooth[smooth.count - 1].kg)))
                            .font(StrandFont.title2)
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                }
                if let change = WeightTrend.weeklyChange(weights) {
                    Text("\(signed(change)) per week over the last 4 weeks")
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }

    private var chart: some View {
        let all = WeightTrend.smoothed(weights)
        let shown = all.filter { $0.day >= cutoff }
        let points = shown.compactMap { p in Self.date(p.day).map { TrendPoint(date: $0, value: display(p.kg)) } }
        return NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("7-day average").strandOverline()
                    Spacer(minLength: 0)
                    if let first = shown.first, let last = shown.last, shown.count > 1 {
                        Text(signed(last.kg - first.kg))
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                if points.count > 1 {
                    let range = axis(points.map(\.value), including: goalKg > 0 ? display(goalKg) : nil)
                    TrendChart(points: points, gradient: ScoreRamp(tint: NoopVisualStyle.iconBlue).gradient,
                               valueRange: range, baselineValue: goalKg > 0 ? display(goalKg) : nil,
                               valueFormat: { unit($0) }, accessibilityLabel: String(localized: "Weight"),
                               yDomain: range)
                } else {
                    Text("Not enough weigh-ins in this time.")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }

    private var fatChart: some View {
        let points = bodyFat.filter { $0.day >= cutoff }
            .compactMap { p in Self.date(p.day).map { TrendPoint(date: $0, value: p.value) } }
        return NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Body fat").strandOverline()
                    Spacer(minLength: 0)
                    if let last = bodyFat.last {
                        Text(verbatim: "\(Self.decimal(last.value)) %")
                            .font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                if points.count > 1 {
                    let range = axis(points.map(\.value), including: nil)
                    TrendChart(points: points, gradient: ScoreRamp(tint: NoopVisualStyle.iconViolet).gradient,
                               valueRange: range, height: 160,
                               valueFormat: { "\(Self.decimal($0)) %" },
                               accessibilityLabel: String(localized: "Body fat"), yDomain: range)
                } else {
                    Text("Not enough weigh-ins in this time.")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }

    private var goalCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Goal weight").strandOverline()
                HStack {
                    TextField("Not set", text: $goalText)
                        .textFieldStyle(.plain)
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .numericKeyboard()
                        .focused($focused, equals: .goal)
                        .onChangeCompat(of: goalText) { text in
                            guard editingGoal else { return }
                            let kg = LiftFormat.number(text).map {
                                LiftFormat.kilograms(fromDisplay: $0, system: unitSystem)
                            } ?? 0
                            GoalStore.set(kg, for: .weight, currentWeight: weights.last?.kg)
                        }
                    Text(UnitFormatter.massUnit(unitSystem)).foregroundStyle(StrandPalette.textSecondary)
                }
                if goalKg > 0, let now = WeightTrend.smoothed(weights).last?.kg {
                    let left = goalKg - now
                    Text(abs(left) < 0.25 ? String(localized: "You're there.")
                                          : String(localized: "\(signed(left)) to go"))
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }

    // MARK: - Helpers

    private func display(_ kg: Double) -> Double { LiftFormat.display(fromKilograms: kg, system: unitSystem) }
    private func unit(_ value: Double) -> String {
        "\(Self.decimal(value)) \(UnitFormatter.massUnit(unitSystem))"
    }
    /// The sign follows the rounded figure, so a tiny drift reads "0 kg" and never "−0 kg".
    private func signed(_ kg: Double) -> String {
        let shown = (display(kg) * 10).rounded() / 10
        return (shown > 0 ? "+" : shown < 0 ? "−" : "") + unit(abs(shown))
    }
    /// One decimal at most, with the separator of the app's language.
    static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(AppLanguage.activeLocale))
    }

    private func axis(_ values: [Double], including goal: Double?) -> ClosedRange<Double> {
        let all = values + (goal.map { [$0] } ?? [])
        let low = all.min() ?? 0, high = all.max() ?? 1
        let pad = max(0.5, (high - low) * 0.15)
        return (low - pad)...(high + pad)
    }

    static func date(_ day: String) -> Date? { Repository.noon(ofDay: day) }

    private func load() async {
        async let weight = repo.series(key: "weight", source: "apple-health", fullHistory: true)
        async let fat = repo.series(key: "body_fat", source: "apple-health", fullHistory: true)
        weights = await weight.filter { $0.value > 0 }.map { WeightTrend.Point(day: $0.day, kg: $0.value) }
            .sorted { $0.day < $1.day }
        bodyFat = await fat.filter { $0.value > 0 }.sorted { $0.day < $1.day }
        if !editingGoal {
            goalText = goalKg > 0 ? LiftFormat.trim((display(goalKg) * 10).rounded() / 10) : ""
        }
        loaded = true
    }
}

extension Repository {
    /// Noon of a `yyyy-MM-dd` day, clear of both midnights so no clock change moves it to a neighbour.
    nonisolated static func noon(ofDay day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian)
            .date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}
