import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// One program as you use it: what is in it, on which days, and the button that starts it.
//
// A pushed page rather than a sheet, because starting presents the running session from the app's root, and
// a sheet still open here would keep it from appearing.

struct LiftProgramDetailView: View {
    let programId: String

    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var session: LiftSessionController
    @Environment(\.dismiss) private var dismiss

    @State private var program: LiftProgramRow?
    @State private var items: [LiftProgramItemRow] = []
    @State private var weekdayMask = 0
    @State private var editing = false
    @State private var explaining: ExerciseDetailTarget?

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    private var setCount: Int { items.reduce(0) { $0 + max(1, $1.targetSets ?? 1) } }

    var body: some View {
        ScreenScaffold(title: "\(program?.name ?? "")", topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                facts
                NoopButton(session.isActive ? "Running" : "Start", systemImage: "play.fill",
                           fullWidth: true, action: start)
                    .disabled(items.isEmpty)
                schedule
                exercises
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { editing = true }.disabled(program == nil)
            }
        }
        .task(id: "\(repo.refreshSeq)-\(session.savedSessions)") { await load() }
        .sheet(isPresented: $editing) {
            if let program { LiftProgramEditorSheet(program: program) { await load() } }
        }
        .sheet(item: $explaining) { ExerciseDetailSheet(name: $0.name) }
    }

    private var facts: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    fact("Duration", String(localized: "\(WorkoutPlanner.estimatedMinutes(items)) min"))
                    Divider().overlay(StrandPalette.hairline)
                    fact("Exercises", "\(items.count)")
                    Divider().overlay(StrandPalette.hairline)
                    fact("Sets", "\(setCount)")
                }
                .fixedSize(horizontal: false, vertical: true)
                let tools = equipment
                if !tools.isEmpty {
                    Divider().overlay(StrandPalette.hairline)
                    Label(tools.map(\.displayName).joined(separator: ", "), systemImage: "dumbbell.fill")
                        .font(StrandFont.subhead)
                }
                if let note = program?.note, !note.isEmpty {
                    Text(note).font(StrandFont.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func fact(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).strandOverline()
            Text(value).font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The tools the library exercises in it use, body weight left out.
    private var equipment: [ExerciseEquipment] {
        let used = items.compactMap { ExerciseCatalog.match($0.exercise) }
            .reduce(into: Set<ExerciseEquipment>()) { set, exercise in
                if !exercise.equipment.contains(.bodyweight) {
                    let owned = exercise.equipment.intersection(WorkoutEquipmentPrefs.decode(
                        UserDefaults.standard.string(forKey: WorkoutEquipmentPrefs.key)
                            ?? WorkoutEquipmentPrefs.defaultValue))
                    set.formUnion(owned.isEmpty ? exercise.equipment : owned)
                }
                set.formUnion(exercise.alsoNeeds)
            }
        return ExerciseEquipment.allCases.filter { used.contains($0) }
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Planned on", overline: "Every week")
            NoopCard {
                WeekdayPicker(mask: Binding(get: { weekdayMask }, set: { mask in
                    weekdayMask = mask
                    Task { await saveSchedule(mask) }
                }))
            }
        }
    }

    private var exercises: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Exercises", overline: "In order")
            if items.isEmpty {
                NoopCard {
                    Text("No exercises yet. Tap Edit to add some.")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                }
            }
            if !items.isEmpty {
                NoopCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(items, id: \.id) { item in
                            exerciseRow(item)
                            if item.id != items.last?.id {
                                Divider().overlay(StrandPalette.hairline).padding(.leading, 92)
                            }
                        }
                    }
                }
            }
        }
    }

    private func exerciseRow(_ item: LiftProgramItemRow) -> some View {
        Button { explaining = ExerciseDetailTarget(name: item.exercise) } label: {
            HStack(spacing: 12) {
                ExerciseThumbnail(name: item.exercise, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.exercise)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text(LiftTargets.summary(item, system: unitSystem))
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(StrandFont.glyph(12, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, NoopMetrics.cardPadding)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func start() {
        guard let program else { return }
        Task { await session.start(program: program, repo: repo) }
    }

    private func saveSchedule(_ mask: Int) async {
        guard var row = program, let store = await repo.storeHandle() else { return }
        row.weekdayMask = mask
        program = row
        _ = try? await store.upsertLiftPrograms([row])
    }

    private func load() async {
        guard let store = await repo.storeHandle() else { return }
        guard let row = ((try? await store.liftPrograms(deviceId: repo.deviceId)) ?? [])
            .first(where: { $0.id == programId }) else {
            // Deleted from its own editor: there is nothing left to show.
            if program != nil { dismiss() }
            return
        }
        program = row
        weekdayMask = row.weekdayMask
        items = (try? await store.liftProgramItems(programId: programId)) ?? []
    }
}

/// A program line's targets in one line, for the editor and the program's page.
enum LiftTargets {
    /// "4 × 8 · 60 kg · 2:00 rest" — only the parts that were actually filled in.
    static func summary(_ item: LiftProgramItemRow, system: UnitSystem) -> String {
        var parts: [String] = []
        if let sets = item.targetSets {
            if let reps = item.targetRepsLow {
                parts.append("\(sets) × \(LiftFormat.bareCount(reps, isTimed: item.isTimed))")
            } else {
                parts.append(String(localized: "\(sets) sets"))
            }
        }
        if let kg = item.targetWeightKg {
            parts.append(LiftFormat.weight(kg, system: system))
        }
        if let rpe = item.targetRpe {
            parts.append(String(localized: "max RPE \(LiftFormat.trim(rpe))"))
        }
        if let rest = item.restSec {
            parts.append(String(localized: "\(LiftFormat.duration(rest)) rest"))
        }
        return parts.isEmpty ? String(localized: "No targets set") : parts.joined(separator: " · ")
    }
}
