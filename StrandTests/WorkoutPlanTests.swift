import XCTest
import StrandAnalytics
import StrandDesign
import WhoopStore
@testable import Strand

/// The workout plan's app layer: figures for the whole library, what a plan saves, and holds in a session.
@MainActor
final class WorkoutPlanTests: XCTestCase {

    func testEveryLibraryExerciseHasADrawing() {
        for exercise in ExerciseCatalog.all {
            XCTAssertTrue(ExerciseFigure.exists(exercise.id), "no drawing for \(exercise.id)")
        }
    }

    private func sessions(_ weekdays: Set<Int>) -> [WorkoutPlanner.Session] {
        WorkoutPlanner.plan(.init(equipment: [.wallBars, .dumbbells], minutes: 15, weekdays: weekdays,
                                  focus: .muscle, level: 2))
    }

    func testSavingAPlanTakesItsDaysFromOtherProgramsOnly() {
        let old = LiftProgramRow(id: "old", deviceId: "d", name: "Old", note: "keep", createdAt: 1, updatedAt: 1,
                                 archived: false, weekdayMask: 0b0000110)          // Mon, Tue
        let free = LiftProgramRow(id: "free", deviceId: "d", name: "Free", note: nil, createdAt: 1, updatedAt: 1,
                                  archived: false, weekdayMask: 0b1000000)         // Sat
        let rows = WorkoutPlanSheet.rows(sessions([2, 4]), replacing: [old, free], deviceId: "d", now: 100,
                                         language: "de")
        XCTAssertEqual(rows.programs.first { $0.id == "old" }?.weekdayMask, 0b0000100, "keeps Tuesday")
        XCTAssertEqual(rows.programs.first { $0.id == "old" }?.note, "keep")
        XCTAssertNil(rows.programs.first { $0.id == "free" }, "an untouched program is not rewritten")
        let new = rows.programs.filter { rows.items[$0.id] != nil }
        XCTAssertEqual(new.count, 2)
        XCTAssertEqual(new.reduce(0) { $0 | $1.weekdayMask }, 0b0001010)
        for items in rows.items.values {
            XCTAssertEqual(items.map(\.ord), Array(0..<items.count))
            for item in items {
                let exercise = ExerciseCatalog.match(item.exercise)
                XCTAssertEqual(item.exercise, exercise?.name.de)
                XCTAssertEqual(item.isTimed, exercise?.isTimed)
            }
        }
    }

    private func controller(buzz: @escaping (UInt8) -> Void = { _ in }) -> LiftSessionController {
        LiftSessionController(buzz: buzz, setStrapHandler: { _ in })
    }

    private let plank = LiftProgramItemRow(id: "i", deviceId: "d", programId: "p", ord: 0,
                                           exercise: "Not in the library", targetSets: 2, targetRepsLow: 40,
                                           targetRepsHigh: nil, targetRpe: nil, targetWeightKg: nil, restSec: 30,
                                           note: nil, isTimed: true)

    func testAHoldKeepsItsSecondsThroughTheWholeSession() throws {
        let plan = LiftSessionController.plan(items: [plank], vocabulary: [])
        XCTAssertTrue(plan[0].isTimed)
        let session = controller()
        session.start(plan: plan, programId: "p", programName: "A")
        defer { session.discard() }
        XCTAssertNil(session.holdTarget, "nothing is held during the warm-up")
        session.advance()
        let slot = LiftSlot(exerciseIndex: 0, setIndex: 1)
        XCTAssertEqual(session.holdTarget, 40)
        XCTAssertEqual(session.setNumbers(for: slot, system: .metric), "40s")
        session.updateSet(slot, weightKg: nil, reps: 75, rpe: nil, isWarmup: false)
        XCTAssertEqual(session.holdTarget, 75, "a typed time beats the plan")
        XCTAssertEqual(session.setNumbers(for: slot, system: .metric), "1:15")

        // A relaunch must not turn seconds back into repetitions.
        let engine = try XCTUnwrap(session.engine)
        let snapshot = LiftSessionPersistence.snapshot(engine: engine, programId: "p", programName: "A",
                                                       pendingValues: [:], pendingWarmups: [])
        let data = try XCTUnwrap(LiftSessionPersistence.encode(snapshot))
        let restored = LiftSessionPersistence.engine(from: try XCTUnwrap(LiftSessionPersistence.decode(data)))
        XCTAssertEqual(restored.plan, engine.plan)
        XCTAssertEqual(restored.holdRemaining(now: engine.stageStartedAt + 10, target: 40), 30)
        XCTAssertEqual(restored.holdRemaining(now: engine.stageStartedAt + 99, target: 40), 0)
    }

    func testLibraryMusclesFillInOnlyForUnknownNames() throws {
        let exercise = try XCTUnwrap(ExerciseCatalog.exercise("pullUp"))
        var item = plank
        item.exercise = exercise.name.en
        XCTAssertEqual(LiftSessionController.plan(items: [item], vocabulary: [])[0].primaryMuscle, exercise.primary)
        let own = LiftExerciseRow(id: "e", deviceId: "d", name: item.exercise, primaryMuscle: .biceps,
                                  secondaryMuscles: [], createdAt: 0, lastUsedTs: nil)
        let line = LiftSessionController.plan(items: [item], vocabulary: [own])[0]
        XCTAssertEqual(line.primaryMuscle, .biceps)
        XCTAssertEqual(line.secondaryMuscles, [])
    }

    // MARK: - Progress

    private func row(_ reps: Int, kg: Double?, timed: Bool = false) -> LiftSetRow {
        LiftSetRow(id: UUID().uuidString, deviceId: "d", sessionId: "s", ord: 0, exercise: "X", primaryMuscle: nil,
                   secondaryMuscles: [], setIndex: 1, weightKg: kg, reps: reps, rpe: nil, isWarmup: false,
                   startTs: nil, endTs: nil, restSec: nil, note: nil, isTimed: timed)
    }

    func testProgressPicksTheMeasureThatFits() {
        XCTAssertEqual(ExerciseProgress.measure(ExerciseProgress.sessions([(1, row(8, kg: 0))])), .reps)
        XCTAssertEqual(ExerciseProgress.measure(ExerciseProgress.sessions([(1, row(8, kg: 20))])), .oneRepMax)
        XCTAssertEqual(ExerciseProgress.measure(ExerciseProgress.sessions([(1, row(40, kg: nil, timed: true))])), .hold)
        let sessions = ExerciseProgress.sessions([(2, row(5, kg: nil)), (1, row(9, kg: nil)), (2, row(7, kg: nil))])
        XCTAssertEqual(sessions.map { ExerciseProgress.Measure.reps.value($0) }, [9, 7])
    }

    // MARK: - Calendar and goals

    func testMonthCellsLineUpWithTheFirstWeekday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        for first in [1, 2] {
            calendar.firstWeekday = first
            for month in 1...12 {
                let start = calendar.date(from: DateComponents(year: 2026, month: month, day: 1))!
                let cells = CalendarMonth.cells(start, calendar)
                XCTAssertEqual(cells.compactMap { $0 }.count, calendar.range(of: .day, in: .month, for: start)!.count)
                for (index, date) in cells.enumerated() {
                    guard let date else { continue }
                    XCTAssertEqual(calendar.component(.weekday, from: date), (first - 1 + index) % 7 + 1)
                    XCTAssertEqual(calendar.component(.hour, from: date), 0, "clock changes must not shift a day")
                }
            }
        }
    }

    func testOnlySetGoalsShowAndWeightCountsFromWhereItStarted() throws {
        let suite = "WorkoutPlanTests.goals"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        d.removePersistentDomain(forName: suite)
        defer { d.removePersistentDomain(forName: suite) }
        XCTAssertTrue(GoalStore.progress(week: .init(), stepsToday: 1, sleepHours: 1, weightKg: 80, d).isEmpty)
        GoalStore.set(8000, for: .steps, d)
        GoalStore.set(80, for: .weight, currentWeight: 90, d)
        let progress = GoalStore.progress(week: .init(), stepsToday: 4000, sleepHours: nil, weightKg: 85, d)
        XCTAssertEqual(progress.map(\.kind), [.steps, .weight])
        XCTAssertEqual(progress.map(\.fraction), [0.5, 0.5])
    }

    // MARK: - Live heart rate alert

    func testTheAlertIsOnlyExpectedWhileHeartRateShouldBeRecorded() {
        func expected(enabled: Bool = true, capture: Bool = false, workout: Bool = false, charging: Bool? = nil) -> Bool {
            LiveRecordingAlertPolicy.isExpected(enabled: enabled, captureWanted: capture,
                                                workoutRunning: workout, charging: charging)
        }
        XCTAssertFalse(expected())
        XCTAssertTrue(expected(capture: true))
        XCTAssertTrue(expected(workout: true, charging: false))
        XCTAssertFalse(expected(capture: true, charging: true))
        XCTAssertFalse(expected(enabled: false, capture: true, workout: true))
    }

    func testTheAlertMovesAtMostOnceAMinute() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(LiveRecordingAlertPolicy.shouldRearm(armedAt: nil, now: now))
        XCTAssertFalse(LiveRecordingAlertPolicy.shouldRearm(armedAt: now.addingTimeInterval(-59), now: now))
        XCTAssertTrue(LiveRecordingAlertPolicy.shouldRearm(armedAt: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(LiveRecordingAlertPolicy.shouldRearm(armedAt: now.addingTimeInterval(500), now: now), "clock set back")
    }

    func testCalendarScoreLevels() {
        XCTAssertEqual([0, 24.9, 25, 50, 69.9, 70, 100].map(CalendarScore.charge.level), [0, 0, 1, 2, 2, 3, 3])
        XCTAssertEqual([0, 25, 50, 75, 100].map(CalendarScore.effort.level), [0, 1, 2, 3, 3])
        XCTAssertEqual([0, 60, 75, 90, 100].map(CalendarScore.rest.level), [0, 1, 2, 3, 3])
    }
}
