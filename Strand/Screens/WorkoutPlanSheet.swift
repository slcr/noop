import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// Build a weekly plan: what is at home, how long, which days, what for. The preview below the choices is the
// plan itself (`WorkoutPlanner` is deterministic), and saving writes it as ordinary programs, so everything
// the Lift Log can do with a program works on it.

struct WorkoutPlanSheet: View {
    let onSaved: () async -> Void

    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss

    @AppStorage(WorkoutEquipmentPrefs.key) private var equipmentRaw = WorkoutEquipmentPrefs.defaultValue
    @AppStorage("workoutPlan.minutes") private var minutes = 20
    @AppStorage("workoutPlan.weekdayMask") private var weekdayMask = 0b0101010   // Mon, Wed, Fri
    @AppStorage("workoutPlan.focus") private var focusRaw = WorkoutPlanner.Focus.muscle.rawValue
    @AppStorage("workoutPlan.level") private var level = 2
    /// Programs already planned, so saving can say which of them give up a day.
    @State private var planned: [LiftProgramRow] = []
    @State private var explaining: ExerciseDetailTarget?
    @State private var saving = false

    private var focus: WorkoutPlanner.Focus { WorkoutPlanner.Focus(rawValue: focusRaw) ?? .muscle }

    private var sessions: [WorkoutPlanner.Session] {
        WorkoutPlanner.plan(.init(equipment: WorkoutEquipmentPrefs.decode(equipmentRaw), minutes: minutes,
                                  weekdays: Set((1...7).filter { PlanWeekdays.contains(weekdayMask, $0) }),
                                  focus: focus, level: level))
    }

    /// Programs that are planned on one of the chosen days now and would be replaced there.
    private var replaced: [LiftProgramRow] { planned.filter { $0.weekdayMask & weekdayMask != 0 } }

    var body: some View {
        ScreenScaffold(title: "Workout plan",
                       subtitle: "Say what you have and how much time, and NOOP puts the sessions together. You can change everything afterwards.",
                       isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                choices
                preview
                footer
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 540, height: 780)
        #endif
        .background(StrandPalette.surfaceBase)
        .sheet(item: $explaining) { ExerciseDetailSheet(name: $0.name) }
        .task {
            guard let store = await repo.storeHandle() else { return }
            planned = ((try? await store.liftPrograms(deviceId: repo.deviceId)) ?? []).filter { $0.weekdayMask != 0 }
        }
    }

    private var choices: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 18) {
                choice("Your equipment") { EquipmentPicker() }
                choice("Time per session") {
                    SegmentedPillControl([10, 15, 20, 30, 45, 60], selection: $minutes,
                                         adaptsToAvailableWidth: true, fillsAvailableWidth: true) { "\($0)" }
                    Text("Minutes, breaks included")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                }
                choice("Training days") { WeekdayPicker(mask: $weekdayMask) }
                choice("Goal") {
                    SegmentedPillControl(WorkoutPlanner.Focus.allCases.map(\.rawValue), selection: $focusRaw,
                                         adaptsToAvailableWidth: true, fillsAvailableWidth: true) { raw in
                        switch WorkoutPlanner.Focus(rawValue: raw) {
                        case .strength: return String(localized: "Strength")
                        case .mobility: return String(localized: "Mobility")
                        default: return String(localized: "Build muscle")
                        }
                    }
                }
                choice("Difficulty") {
                    SegmentedPillControl([1, 2, 3], selection: $level,
                                         adaptsToAvailableWidth: true, fillsAvailableWidth: true) { value in
                        switch value {
                        case 1: return String(localized: "Easy")
                        case 2: return String(localized: "Medium")
                        default: return String(localized: "Hard")
                        }
                    }
                }
            }
        }
    }

    private func choice<Content: View>(_ label: LocalizedStringKey,
                                       @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).strandOverline()
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var preview: some View {
        let sessions = sessions
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Your week", overline: "Preview")
            if sessions.isEmpty {
                NoopCard {
                    Text("Choose at least one training day.")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                }
            }
            ForEach(sessions) { session in
                NoopCard {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.name(session, in: sessions))
                                .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                            Text("\(PlanWeekdays.summary(session.weekdayMask) ?? "") · about \(session.minutes) min")
                                .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        }
                        ForEach(session.lines) { line in
                            Button { explaining = ExerciseDetailTarget(name: line.exercise.displayName) } label: {
                                HStack(spacing: 12) {
                                    ExerciseThumbnail(name: line.exercise.displayName, size: 48)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(line.exercise.displayName)
                                            .font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                                            .multilineTextAlignment(.leading)
                                        Text("\(line.sets) × \(LiftFormat.bareCount(line.count, isTimed: line.exercise.isTimed))")
                                            .font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textSecondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            if !replaced.isEmpty, !sessions.isEmpty {
                Text("These days move to the new plan. Your other programs stay saved: \(replaced.map(\.name).joined(separator: ", "))")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Save plan") { Task { await save() } }
                .buttonStyle(.noopPrimary)
                .disabled(saving || sessions.isEmpty)
        }
    }

    /// "Full body A", or without the letter when the plan has only one of that kind.
    static func name(_ session: WorkoutPlanner.Session, in all: [WorkoutPlanner.Session]) -> String {
        let base: String
        switch session.kind {
        case .fullBody: base = String(localized: "Full body")
        case .upperBody: base = String(localized: "Upper body")
        case .lowerBody: base = String(localized: "Lower body")
        case .mobility: base = String(localized: "Mobility")
        }
        guard all.filter({ $0.kind == session.kind }).count > 1 else { return base }
        return "\(base) \(["A", "B", "C"][min(session.variant, 2)])"
    }

    /// The programs planned on any of `days`, without those days.
    static func freeing(_ days: Int, in programs: [LiftProgramRow]) -> [LiftProgramRow] {
        programs.filter { $0.weekdayMask & days != 0 }.map { row in
            var freed = row
            freed.weekdayMask &= ~days
            return freed
        }
    }

    /// The rows a plan saves: its programs, their exercise lines, and the programs that give up a day to it.
    static func rows(_ sessions: [WorkoutPlanner.Session], replacing existing: [LiftProgramRow],
                     deviceId: String, now: Int, language: String)
        -> (programs: [LiftProgramRow], items: [String: [LiftProgramItemRow]]) {
        let taken = sessions.reduce(0) { $0 | $1.weekdayMask }
        var programs = freeing(taken, in: existing)
        var items: [String: [LiftProgramItemRow]] = [:]
        // Newest first is how the list sorts, so the first session gets the latest stamp.
        for (index, session) in sessions.enumerated() {
            let id = UUID().uuidString
            let stamp = now + sessions.count - index
            programs.append(LiftProgramRow(id: id, deviceId: deviceId, name: name(session, in: sessions),
                                           note: nil, createdAt: stamp, updatedAt: stamp, archived: false,
                                           weekdayMask: session.weekdayMask))
            items[id] = session.lines.enumerated().map { ord, line in
                LiftProgramItemRow(id: UUID().uuidString, deviceId: deviceId, programId: id, ord: ord,
                                   exercise: line.exercise.name.text(language), targetSets: line.sets,
                                   targetRepsLow: line.count, targetRepsHigh: nil, targetRpe: nil,
                                   targetWeightKg: nil, restSec: line.restSec, note: nil,
                                   isTimed: line.exercise.isTimed)
            }
        }
        return (programs, items)
    }

    private func save() async {
        guard !saving, let store = await repo.storeHandle() else { return }
        saving = true
        defer { saving = false }
        let current = (try? await store.liftPrograms(deviceId: repo.deviceId)) ?? []
        let rows = Self.rows(sessions, replacing: current, deviceId: repo.deviceId,
                             now: Int(Date().timeIntervalSince1970), language: ExerciseLanguage.current)
        _ = try? await store.upsertLiftPrograms(rows.programs)
        for (id, items) in rows.items {
            _ = try? await store.replaceLiftProgramItems(programId: id, items: items)
        }
        await onSaved()
        dismiss()
    }
}
