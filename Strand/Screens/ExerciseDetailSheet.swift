import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// One exercise explained: what it trains, how it is done, and how it has gone so far.
//
// The picture and the steps come from the built-in library (`ExerciseCatalog`). An exercise the user named
// themselves has neither, so it opens on its progress instead of an empty page.

/// The language the library's texts are shown in: the one the app is running in.
enum ExerciseLanguage {
    static var current: String { Bundle.main.preferredLocalizations.first ?? "en" }
}

extension CatalogExercise {
    var displayName: String { name.text(ExerciseLanguage.current) }
}

extension ExerciseEquipment {
    var displayName: String {
        switch self {
        case .bodyweight: return String(localized: "Body weight")
        case .wallBars:   return String(localized: "Wall bars")
        case .dumbbells:  return String(localized: "Dumbbells")
        case .bench:      return String(localized: "Bench")
        case .kettlebell: return String(localized: "Kettlebell")
        case .band:       return String(localized: "Resistance band")
        case .pullUpBar:  return String(localized: "Pull-up bar")
        case .rings:      return String(localized: "Gymnastic rings")
        case .abWheel:    return String(localized: "Ab wheel")
        case .pushUpBars: return String(localized: "Push-up bars")
        case .yogaMat:    return String(localized: "Yoga mat")
        case .gravelBike: return String(localized: "Gravel bike")
        }
    }

    var symbol: String {
        switch self {
        case .bodyweight: return "figure.arms.open"
        case .wallBars:   return "line.3.horizontal"
        case .dumbbells:  return "dumbbell.fill"
        case .bench:      return "chair.lounge.fill"
        case .kettlebell: return "scalemass.fill"
        case .band:       return "lasso"
        case .pullUpBar:  return "figure.play"
        case .rings:      return "circle.grid.2x1"
        case .abWheel:    return "circle.circle"
        case .pushUpBars: return "figure.strengthtraining.functional"
        case .yogaMat:    return "figure.yoga"
        case .gravelBike: return "bicycle"
        }
    }
}

extension LiftMuscle {
    /// The areas of the drawn figure this muscle colours.
    var figure: FigureMuscle {
        switch self {
        case .chest: return .chest
        case .frontDelts, .sideDelts, .rearDelts: return .shoulders
        case .triceps: return .triceps
        case .lats: return .lats
        case .upperBack, .traps: return .upperBack
        case .biceps: return .biceps
        case .forearms: return .forearms
        case .quads: return .quads
        case .hamstrings: return .hamstrings
        case .glutes: return .glutes
        case .adductors, .abductors: return .hips
        case .calves: return .calves
        case .abs: return .abs
        case .obliques: return .obliques
        case .lowerBack: return .lowerBack
        case .neck: return .neck
        }
    }
}

extension ExerciseFigure {
    init(_ exercise: CatalogExercise, animated: Bool = true) {
        self.init(exerciseId: exercise.id, primary: [exercise.primary.figure],
                  secondary: Set(exercise.secondary.map(\.figure)), animated: animated)
    }
}

/// The small picture beside an exercise's name; a dumbbell for the user's own exercises.
struct ExerciseThumbnail: View {
    let name: String
    var animated = false
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NoopVisualStyle.inset)
            if let exercise = ExerciseCatalog.match(name) {
                ExerciseFigure(exercise, animated: animated).padding(3)
            } else {
                Image(systemName: "dumbbell.fill")
                    .font(StrandFont.glyph(size * 0.32, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Which exercise a detail sheet shows. A wrapper so a plain name can present a sheet.
struct ExerciseDetailTarget: Identifiable {
    let name: String
    var id: String { name }
}

struct ExerciseDetailSheet: View {
    let name: String

    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss

    private enum Tab: Hashable { case info, steps, progress }
    @State private var tab: Tab = .info
    @State private var history: [ExerciseProgress.Session] = []
    @State private var loaded = false

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    private var exercise: CatalogExercise? { ExerciseCatalog.match(name) }

    var body: some View {
        ScreenScaffold(title: "\(name)", isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if let exercise {
                    figure(exercise)
                    SegmentedPillControl([Tab.info, .steps, .progress], selection: $tab,
                                         adaptsToAvailableWidth: true, fillsAvailableWidth: true) { tab in
                        switch tab {
                        case .info:     return String(localized: "Info")
                        case .steps:    return String(localized: "How to")
                        case .progress: return String(localized: "Progress")
                        }
                    }
                    switch tab {
                    case .info:     info(exercise)
                    case .steps:    steps(exercise)
                    case .progress: progress
                    }
                } else {
                    progress
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 520, height: 720)
        #endif
        .background(StrandPalette.surfaceBase)
        .task { await load() }
    }

    private func figure(_ exercise: CatalogExercise) -> some View {
        ExerciseFigure(exercise)
            .frame(maxWidth: .infinity)
            .frame(height: 240)
            .padding(12)
            .noopPanel()
            .accessibilityElement()
            .accessibilityLabel("Animated drawing of the exercise")
    }

    // MARK: - Info

    private func info(_ exercise: CatalogExercise) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            NoopCard {
                VStack(alignment: .leading, spacing: 12) {
                    fact("Trains", exercise.primary.displayName, tint: StrandPalette.effortColor)
                    if !exercise.secondary.isEmpty {
                        Divider().overlay(StrandPalette.hairline)
                        fact("Also works", exercise.secondary.map(\.displayName).joined(separator: ", "))
                    }
                    Divider().overlay(StrandPalette.hairline)
                    fact("Equipment", equipmentText(exercise))
                    Divider().overlay(StrandPalette.hairline)
                    fact("Difficulty", levelText(exercise.level))
                    Divider().overlay(StrandPalette.hairline)
                    fact("Suggested", suggestionText(exercise))
                }
            }
            videoLink(exercise)
        }
    }

    private func fact(_ label: LocalizedStringKey, _ value: String,
                      tint: Color = StrandPalette.textPrimary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 0)
            Text(value)
                .font(StrandFont.headline)
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func equipmentText(_ exercise: CatalogExercise) -> String {
        let either = ExerciseEquipment.allCases.filter { exercise.equipment.contains($0) }.map(\.displayName)
        let also = ExerciseEquipment.allCases.filter { exercise.alsoNeeds.contains($0) }.map(\.displayName)
        return ([either.joined(separator: " / ")] + also).joined(separator: " + ")
    }

    private func levelText(_ level: Int) -> String {
        switch level {
        case 1: return String(localized: "Easy to start")
        case 2: return String(localized: "Needs some strength")
        default: return String(localized: "Hard")
        }
    }

    private func suggestionText(_ exercise: CatalogExercise) -> String {
        let count = LiftFormat.count(exercise.count, isTimed: exercise.isTimed)
        return exercise.perSide ? String(localized: "\(count) per side") : count
    }

    /// A YouTube search, opened outside NOOP and only when tapped, so nothing here goes online by itself.
    @ViewBuilder
    private func videoLink(_ exercise: CatalogExercise) -> some View {
        if let url = exercise.videoSearchURL(language: ExerciseLanguage.current) {
            Link(destination: url) {
                NoopCard {
                    HStack(spacing: 12) {
                        IconTile(symbol: "play.fill", tint: NoopVisualStyle.iconRed)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Watch a short video")
                                .font(StrandFont.headline)
                                .foregroundStyle(StrandPalette.textPrimary)
                            Text("Opens YouTube with clips under 4 minutes")
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(StrandFont.glyph(12, weight: .semibold))
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - How to

    private func steps(_ exercise: CatalogExercise) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            NoopCard {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(exercise.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text(verbatim: "\(index + 1)")
                                .font(StrandFont.captionNumber)
                                .foregroundStyle(StrandPalette.effortColor)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(StrandPalette.effortColor.opacity(0.14)))
                            Text(step.text(ExerciseLanguage.current))
                                .font(StrandFont.body)
                                .foregroundStyle(StrandPalette.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            videoLink(exercise)
            Text("Stop when something hurts. This is general guidance, not medical advice.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Progress

    @ViewBuilder
    private var progress: some View {
        if history.isEmpty {
            if loaded {
                DataPendingNote(title: "Not done yet",
                                message: "Your sets and your best ones show up here after the first session.",
                                symbol: "chart.line.uptrend.xyaxis")
            }
        } else {
            let measure = ExerciseProgress.measure(history)
            let points = history.compactMap { session in
                measure.value(session).map { TrendPoint(date: session.date, value: shown($0, measure)) }
            }
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                NoopCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(title(measure)).strandOverline()
                            Spacer(minLength: 0)
                            if let best = points.map(\.value).max() {
                                Text("Best \(format(best, measure))")
                                    .font(StrandFont.captionNumber)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                        }
                        if points.count > 1 {
                            let range = ExerciseProgress.axis(points.map(\.value))
                            TrendChart(points: points, gradient: ScoreRamp.effort.gradient, valueRange: range,
                                       height: 180, valueFormat: { format($0, measure) }, yDomain: range)
                        } else if let only = points.first {
                            Text(format(only.value, measure))
                                .font(StrandFont.title1)
                                .foregroundStyle(StrandPalette.textPrimary)
                        }
                    }
                }
                NoopCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(history.suffix(12).reversed().enumerated()), id: \.offset) { index, session in
                            if index > 0 { Divider().overlay(StrandPalette.hairline) }
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(session.date.formatted(.dateTime.day().month().locale(AppLanguage.activeLocale)))
                                    .font(StrandFont.caption)
                                    .foregroundStyle(StrandPalette.textSecondary)
                                    .frame(width: 64, alignment: .leading)
                                Text(session.sets.map(setText).joined(separator: ", "))
                                    .font(StrandFont.bodyNumber)
                                    .foregroundStyle(StrandPalette.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, NoopMetrics.cardPadding)
                            .padding(.vertical, 12)
                        }
                    }
                }
                if measure == .oneRepMax {
                    Text("The strength line is an estimated one-rep maximum, worked out from your best set of each session.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func setText(_ set: LiftSetRow) -> String {
        guard let reps = set.reps else { return "—" }
        let count = LiftFormat.bareCount(reps, isTimed: set.isTimed)
        guard let kg = set.weightKg, kg > 0 else { return count }
        return "\(count) × \(LiftFormat.weight(kg, system: unitSystem))"
    }

    private func title(_ measure: ExerciseProgress.Measure) -> LocalizedStringKey {
        switch measure {
        case .hold: return "Longest hold"
        case .oneRepMax: return "Estimated strength"
        case .reps: return "Most reps in a set"
        }
    }

    private func shown(_ value: Double, _ measure: ExerciseProgress.Measure) -> Double {
        measure == .oneRepMax ? LiftFormat.display(fromKilograms: value, system: unitSystem) : value
    }

    private func format(_ value: Double, _ measure: ExerciseProgress.Measure) -> String {
        switch measure {
        case .hold: return LiftFormat.duration(Int(value.rounded()))
        case .oneRepMax: return "\(LiftFormat.trim((value * 2).rounded() / 2)) \(LiftFormat.weightUnit(unitSystem))"
        case .reps: return LiftFormat.count(Int(value.rounded()), isTimed: false)
        }
    }

    private func load() async {
        defer { loaded = true }
        guard let store = await repo.storeHandle() else { return }
        // A plan saved in one language and continued in another is still the same exercise.
        var names: Set<String> = [name]
        if let exercise { names.formUnion([exercise.name.en, exercise.name.de]) }
        var rows: [(sessionTs: Int, set: LiftSetRow)] = []
        for known in names {
            rows += (try? await store.liftHistory(deviceId: repo.deviceId, exercise: known)) ?? []
        }
        history = ExerciseProgress.sessions(rows)
        if exercise == nil { tab = .progress }
    }
}

/// An exercise's past sessions, and the one number that best says whether it is getting better.
enum ExerciseProgress {
    struct Session: Equatable {
        let date: Date
        var sets: [LiftSetRow]
    }

    enum Measure {
        case hold, oneRepMax, reps

        func value(_ session: Session) -> Double? {
            switch self {
            case .hold:
                return session.sets.filter(\.isTimed).compactMap(\.reps).max().map(Double.init)
            case .oneRepMax:
                return session.sets.filter { !$0.isTimed }
                    .compactMap { LiftMetrics.estimatedOneRepMaxKg(weightKg: $0.weightKg, reps: $0.reps) }.max()
            case .reps:
                return session.sets.filter { !$0.isTimed }.compactMap(\.reps).max().map(Double.init)
            }
        }
    }

    static func sessions(_ rows: [(sessionTs: Int, set: LiftSetRow)]) -> [Session] {
        Dictionary(grouping: rows, by: \.sessionTs)
            .sorted { $0.key < $1.key }
            .map { Session(date: Date(timeIntervalSince1970: TimeInterval($0.key)),
                           sets: $0.value.map(\.set).sorted { $0.ord < $1.ord }) }
    }

    /// Strength when any session has a weight to work it out from, else the longest hold or most reps,
    /// whichever the exercise was last logged as.
    static func measure(_ sessions: [Session]) -> Measure {
        if sessions.last?.sets.last?.isTimed == true { return .hold }
        return sessions.contains { Measure.oneRepMax.value($0) ?? 0 > 0 } ? .oneRepMax : .reps
    }

    /// The axis around the values with some air, never flat.
    static func axis(_ values: [Double]) -> ClosedRange<Double> {
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let pad = max((high - low) * 0.2, max(1, high * 0.05))
        return max(0, low - pad)...(high + pad)
    }
}
