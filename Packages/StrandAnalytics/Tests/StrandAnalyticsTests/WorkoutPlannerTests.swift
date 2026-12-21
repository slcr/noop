import XCTest
import WhoopStore
@testable import StrandAnalytics

final class WorkoutPlannerTests: XCTestCase {

    private func request(_ equipment: Set<ExerciseEquipment> = [.wallBars, .dumbbells], minutes: Int = 15,
                         weekdays: Set<Int> = [2, 4, 6], focus: WorkoutPlanner.Focus = .muscle,
                         level: Int = 2) -> WorkoutPlanner.Request {
        .init(equipment: equipment, minutes: minutes, weekdays: weekdays, focus: focus, level: level)
    }

    func testEveryExerciseFitsTheEquipmentAndLevel() {
        for focus in WorkoutPlanner.Focus.allCases {
            for owned in [Set<ExerciseEquipment>(), [.wallBars], [.dumbbells], [.wallBars, .dumbbells], Set(ExerciseEquipment.allCases)] {
                for level in 1...3 {
                    let plan = WorkoutPlanner.plan(request(owned, minutes: 30, focus: focus, level: level))
                    XCTAssertFalse(plan.isEmpty, "\(focus) \(owned) \(level)")
                    for line in plan.flatMap(\.lines) {
                        XCTAssertTrue(line.exercise.isAvailable(with: owned), "\(line.exercise.id) needs more than \(owned)")
                        XCTAssertLessThanOrEqual(line.exercise.level, level, line.exercise.id)
                    }
                }
            }
        }
    }

    func testEachChosenDayIsPlannedExactlyOnce() {
        for count in 1...7 {
            let days = Set(1...count)
            let plan = WorkoutPlanner.plan(request(weekdays: days))
            XCTAssertEqual(plan.flatMap { Array($0.weekdays) }.sorted(), days.sorted(), "\(count) days")
        }
        XCTAssertTrue(WorkoutPlanner.plan(request(weekdays: [])).isEmpty)
    }

    func testSessionsStayWithinTheTimeAndNeverRepeatAnExercise() {
        for minutes in [15, 20, 30, 45, 60] {
            for session in WorkoutPlanner.plan(request(minutes: minutes)) {
                XCTAssertLessThanOrEqual(session.minutes, minutes, "\(session.id) at \(minutes)")
                XCTAssertGreaterThanOrEqual(session.lines.count, 3)
                XCTAssertEqual(Set(session.lines.map(\.id)).count, session.lines.count)
            }
        }
    }

    func testMoreTimeNeverMeansFewerSets() {
        let sets = [15, 30, 60].map { minutes in
            WorkoutPlanner.plan(request(minutes: minutes)).first?.lines.reduce(0) { $0 + $1.sets } ?? 0
        }
        XCTAssertEqual(sets, sets.sorted())
        XCTAssertGreaterThan(sets[2], sets[0])
    }

    func testTheToolsAtHomeAreUsed() {
        let used = WorkoutPlanner.plan(request(minutes: 30)).flatMap(\.lines).map(\.exercise.equipment)
        XCTAssertTrue(used.contains { $0.contains(.wallBars) })
        XCTAssertTrue(used.contains { $0.contains(.dumbbells) })
    }

    func testEveryIndoorToolGetsATurn() {
        let home: Set<ExerciseEquipment> = [.wallBars, .dumbbells, .band, .rings, .abWheel, .pushUpBars, .yogaMat, .gravelBike]
        let lines = WorkoutPlanner.plan(request(home, minutes: 30)).flatMap(\.lines)
        for tool in home.subtracting([.gravelBike]) {
            XCTAssertTrue(lines.contains { $0.exercise.equipment.contains(tool) }, "\(tool) is never used")
        }
        XCTAssertFalse(lines.contains { $0.exercise.pattern == .ride }, "a ride is not part of a session at home")
    }

    func testWeekdayMaskMatchesTheStoredForm() {
        let plan = WorkoutPlanner.plan(request(weekdays: [1, 7]))
        let mask = plan.reduce(0) { $0 | $1.weekdayMask }
        XCTAssertEqual(mask, 0b1000001)
        let row = LiftProgramRow(id: "p", deviceId: "d", name: "n", note: nil, createdAt: 0, updatedAt: 0,
                                 archived: false, weekdayMask: mask)
        XCTAssertEqual((1...7).filter(row.isPlanned(onWeekday:)), [1, 7])
    }

    func testAHoldCountsItsSecondsAndASideTwice() throws {
        let hang = try XCTUnwrap(ExerciseCatalog.exercise("hang"))
        XCTAssertEqual(WorkoutPlanner.workSeconds(hang, count: 30), 30)
        let side = try XCTUnwrap(ExerciseCatalog.all.first { $0.perSide && $0.isTimed })
        XCTAssertEqual(WorkoutPlanner.workSeconds(side, count: 30), 60)
    }

    // MARK: - The library

    func testLibraryIsCompleteAndFindableInBothLanguages() {
        XCTAssertEqual(Set(ExerciseCatalog.all.map(\.id)).count, ExerciseCatalog.all.count)
        for exercise in ExerciseCatalog.all {
            XCTAssertEqual(ExerciseCatalog.match(exercise.name.en)?.id, exercise.id)
            XCTAssertEqual(ExerciseCatalog.match("  \(exercise.name.de.lowercased()) ")?.id, exercise.id)
            XCTAssertGreaterThanOrEqual(exercise.steps.count, 3, exercise.id)
            XCTAssertFalse(exercise.steps.contains { $0.en.isEmpty || $0.de.isEmpty }, exercise.id)
            XCTAssertFalse(exercise.secondary.contains(exercise.primary), exercise.id)
            XCTAssertEqual(exercise.videoSearchURL(language: "de")?.host, "www.youtube.com")
        }
        XCTAssertNil(ExerciseCatalog.match("My own thing"))
    }

    // MARK: - Holds in the figures

    private func set(_ reps: Int, kg: Double? = nil, timed: Bool, ord: Int) -> LiftSetRow {
        LiftSetRow(id: "\(ord)", deviceId: "d", sessionId: "s", ord: ord, exercise: "X", primaryMuscle: nil,
                   secondaryMuscles: [], setIndex: ord, weightKg: kg, reps: reps, rpe: nil, isWarmup: false,
                   startTs: nil, endTs: nil, restSec: nil, note: nil, isTimed: timed)
    }

    func testAHoldAddsNoVolumeAndNoOneRepMax() throws {
        let holds = [set(30, kg: 10, timed: true, ord: 1), set(45, kg: 5, timed: true, ord: 2)]
        XCTAssertNil(LiftMetrics.volumeLoadKg(holds))
        let summary = try XCTUnwrap(LiftMetrics.perExercise(holds).first)
        XCTAssertEqual(summary.bestReps, 45, "the longest hold, not the heaviest")
        XCTAssertNil(summary.bestEstimatedOneRepMaxKg)
        XCTAssertTrue(summary.isTimed)
        XCTAssertEqual(LiftMetrics.volumeLoadKg(holds + [set(10, kg: 10, timed: false, ord: 3)]), 100)
    }
}
