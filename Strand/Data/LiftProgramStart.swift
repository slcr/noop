import Foundation
import StrandAnalytics
import WhoopStore

// Turning a saved program into a running session, in one place: the Lift Log list, its "planned today" card
// and the program's own page all start a program, and must start the same thing.

extension LiftSessionController {

    /// Flatten a program into the plan the session runs. The plan is SNAPSHOT at start: editing or deleting
    /// the program mid-session cannot change what is being tapped through.
    ///
    /// The muscles come from the user's own exercise names first, then from the built-in library, so a plan
    /// NOOP built counts toward the right muscles without filling the user's list with library names.
    static func plan(items: [LiftProgramItemRow], vocabulary: [LiftExerciseRow]) -> [LiftPlanItem] {
        items.map { item in
            let known = vocabulary.first { $0.name == item.exercise }
            let library = known == nil ? ExerciseCatalog.match(item.exercise) : nil
            return LiftPlanItem(exercise: item.exercise,
                                primaryMuscle: known?.primaryMuscle ?? library?.primary,
                                secondaryMuscles: known?.secondaryMuscles ?? library?.secondary ?? [],
                                targetSets: item.targetSets,
                                restSec: item.restSec,
                                targetRepsLow: item.targetRepsLow,
                                targetRepsHigh: item.targetRepsHigh,
                                targetRpe: item.targetRpe,
                                targetWeightKg: item.targetWeightKg,
                                note: item.note,
                                // Carried so a set added or dropped mid-session can be written back
                                // onto the line it came from, and be there next time.
                                programItemId: item.id,
                                isTimed: item.isTimed)
        }
    }

    /// Start a saved program, or open the session already running: two live sessions would both claim the
    /// strap gesture and both write the in-flight snapshot. A program without exercises starts nothing.
    func start(program: LiftProgramRow, repo: Repository) async {
        guard let store = await repo.storeHandle() else { return }
        let items = (try? await store.liftProgramItems(programId: program.id)) ?? []
        guard !items.isEmpty else { return }
        let vocabulary = (try? await store.liftExercises(deviceId: repo.deviceId)) ?? []
        guard !isActive else {
            isPresented = true
            return
        }
        start(plan: Self.plan(items: items, vocabulary: vocabulary),
              programId: program.id, programName: program.name)
    }
}
