import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// A workout the Coach wrote, as a card in the chat. Saving makes it an ordinary Lift Log program, so
// starting, editing, the calendar and the strap's haptics all work as they do for any other.

struct CoachWorkoutCard: View {
    let workout: CoachWorkout
    /// Made from the reply and the workout's place in it: saving twice cannot leave two copies, and a
    /// reopened chat still knows what was saved.
    let programId: String

    @EnvironmentObject private var repo: Repository
    @State private var saved = false
    @State private var saving = false
    @State private var failed = false
    @State private var movedFrom: [String] = []
    @State private var explaining: ExerciseDetailTarget?

    private var title: String { workout.name.isEmpty ? String(localized: "Workout") : workout.name }

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    Text(verbatim: [PlanWeekdays.summary(workout.weekdayMask),
                                    String(localized: "about \(workout.minutes) min")]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
                ForEach(workout.lines) { line in
                    Button { explaining = ExerciseDetailTarget(name: line.exercise.displayName) } label: { row(line) }
                        .buttonStyle(.plain)
                }
                if !workout.leftOut.isEmpty {
                    note("Left out, because it is not in the library or needs other equipment: \(workout.leftOut.joined(separator: ", "))")
                }
                if !movedFrom.isEmpty {
                    note("These days move to the new plan. Your other programs stay saved: \(movedFrom.joined(separator: ", "))")
                }
                if failed { note("Could not save. Please try again.") }
                Button { Task { await save() } } label: {
                    Label(saved ? "Saved in the Lift Log" : "Save to Lift Log",
                          systemImage: saved ? "checkmark" : "plus")
                }
                .buttonStyle(NoopButtonStyle(saved ? .secondary : .primary, fullWidth: true))
                .disabled(saved || saving)
            }
        }
        .task(id: repo.refreshSeq) { await load() }
        .sheet(item: $explaining) { ExerciseDetailSheet(name: $0.name) }
    }

    private func row(_ line: CoachWorkout.Line) -> some View {
        HStack(spacing: 12) {
            ExerciseThumbnail(name: line.exercise.displayName, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.exercise.displayName)
                    .font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(verbatim: Self.target(line))
                    .font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func target(_ line: CoachWorkout.Line) -> String {
        let count = "\(line.sets) × \(LiftFormat.bareCount(line.count, isTimed: line.exercise.isTimed))"
        guard let kg = line.weightKg else { return count }
        let system = UnitSystem(rawValue: UserDefaults.standard.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric
        return "\(count) · \(LiftFormat.weight(kg, system: system))"
    }

    // MARK: - Saving

    private func load() async {
        guard let store = await repo.storeHandle() else { return }
        let programs = (try? await store.liftPrograms(deviceId: repo.deviceId, includeArchived: true)) ?? []
        saved = programs.contains { $0.id == programId }
        movedFrom = saved ? [] : programs.filter { !$0.archived && $0.weekdayMask & workout.weekdayMask != 0 }.map(\.name)
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        guard let store = await repo.storeHandle() else { failed = true; return }
        do {
            let current = try await store.liftPrograms(deviceId: repo.deviceId)
            let rows = Self.rows(workout, programId: programId, title: title, existing: current, deviceId: repo.deviceId,
                                 now: Int(Date().timeIntervalSince1970), language: ExerciseLanguage.current)
            _ = try await store.upsertLiftPrograms(rows.programs)
            _ = try await store.replaceLiftProgramItems(programId: programId, items: rows.items)
            failed = false
            saved = true
            movedFrom = []
        } catch {
            failed = true
        }
    }

    /// What saving writes: the workout as a program, and the programs that give up a day to it.
    static func rows(_ workout: CoachWorkout, programId: String, title: String, existing: [LiftProgramRow],
                     deviceId: String, now: Int, language: String)
        -> (programs: [LiftProgramRow], items: [LiftProgramItemRow]) {
        var programs = WorkoutPlanSheet.freeing(workout.weekdayMask, in: existing)
        programs.append(LiftProgramRow(id: programId, deviceId: deviceId, name: title, note: nil, createdAt: now,
                                       updatedAt: now, archived: false, weekdayMask: workout.weekdayMask))
        let items = workout.lines.enumerated().map { ord, line in
            LiftProgramItemRow(id: "\(programId)-\(ord)", deviceId: deviceId, programId: programId, ord: ord,
                               exercise: line.exercise.name.text(language), targetSets: line.sets,
                               targetRepsLow: line.count, targetRepsHigh: nil, targetRpe: nil,
                               targetWeightKg: line.weightKg, restSec: line.restSec, note: nil,
                               isTimed: line.exercise.isTimed)
        }
        return (programs, items)
    }

    /// The reply as plain text, for copying, sharing, the journal and VoiceOver: workouts as short lists.
    static func plainText(_ parts: [CoachWorkout.Part]) -> String {
        parts.compactMap { part -> String? in
            switch part {
            case .text(let text): return text
            case .workout(let workout):
                return (["**\(workout.name)**"] + workout.lines.map { "- \($0.exercise.displayName): \(target($0))" })
                    .joined(separator: "\n")
            case .unfinished, .unreadable: return nil
            }
        }.joined(separator: "\n\n")
    }
}
