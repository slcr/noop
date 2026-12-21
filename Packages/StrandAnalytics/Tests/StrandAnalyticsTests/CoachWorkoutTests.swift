import XCTest
@testable import StrandAnalytics

final class CoachWorkoutTests: XCTestCase {
    private let home: Set<ExerciseEquipment> = [.bodyweight, .dumbbells, .rings]

    private func reply(_ json: String) -> String { "Here you go.\n\n```noop-workout\n\(json)\n```\n\nHave fun!" }

    func testAWorkoutIsReadBetweenItsText() throws {
        let parts = CoachWorkout.parts(of: reply(#"{"name":"Pull","days":["mon","Thursday"],"exercises":[{"id":"ringRow","sets":4,"count":8,"rest":75},{"id":"gobletSquat","kg":12.5}]}"#), equipment: home)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.first, .text("Here you go."))
        XCTAssertEqual(parts.last, .text("Have fun!"))
        guard case .workout(let workout) = parts[1] else { return XCTFail("no workout") }
        XCTAssertEqual(workout.name, "Pull")
        XCTAssertEqual(workout.weekdayMask, 0b0010010)
        XCTAssertEqual(workout.lines.map(\.id), ["ringRow", "gobletSquat"])
        XCTAssertEqual(workout.lines[0].sets, 4)
        XCTAssertEqual(workout.lines[0].count, 8)
        XCTAssertEqual(workout.lines[0].restSec, 75)
        XCTAssertEqual(workout.lines[1].weightKg, 12.5)
        XCTAssertGreaterThan(workout.minutes, 0)
    }

    func testOnlyWhatFitsTheEquipmentGetsThrough() {
        let parts = CoachWorkout.parts(of: reply(#"{"name":"X","exercises":[{"id":"abWheelKnees"},{"id":"legPress"},{"name":"Rudern an den Ringen"},{"id":"ringRow"}]}"#), equipment: home)
        guard case .workout(let workout) = parts[1] else { return XCTFail("no workout") }
        XCTAssertEqual(workout.lines.map(\.id), ["ringRow"], "matched by name, and named only once")
        XCTAssertEqual(workout.leftOut, ["Ab wheel rollout from the knees", "legPress"])
    }

    func testNumbersAreClampedAndMissingOnesFilled() {
        let parts = CoachWorkout.parts(of: reply(#"{"exercises":[{"id":"ringRow","sets":99,"count":-4,"rest":"90","kg":20},{"id":"plank","count":1e300},{"id":"gobletSquat","kg":-3}]}"#), equipment: home)
        guard case .workout(let workout) = parts[1] else { return XCTFail("no workout") }
        XCTAssertEqual(workout.lines.map(\.sets), [10, 3, 3])
        XCTAssertEqual(workout.lines[0].count, 1)
        XCTAssertEqual(workout.lines[0].restSec, 90)
        XCTAssertEqual(workout.lines[1].count, 14_400)
        XCTAssertEqual(workout.lines.map(\.weightKg), [nil, nil, nil], "no weight for rings or a hold, none below zero")
        XCTAssertEqual(workout.name, "")
    }

    func testABlockThatIsArrivingOrBrokenNeverShowsItsJSON() {
        XCTAssertEqual(CoachWorkout.parts(of: "Ok\n```noop-workout\n{\"name\":\"Pu", equipment: home), [.text("Ok"), .unfinished])
        XCTAssertEqual(CoachWorkout.parts(of: "```noop-workout\n{oops\n```", equipment: home), [.unreadable])
        XCTAssertEqual(CoachWorkout.parts(of: "```noop-workout\n{\"exercises\":[{\"id\":\"abWheelKnees\"}]}\n```", equipment: home), [.unreadable])
        XCTAssertEqual(CoachWorkout.parts(of: "Plain **text**\n\n- a", equipment: home), [.text("Plain **text**\n\n- a")])
    }

    /// The Coach can only offer what it is told about, and is told about nothing the user cannot do.
    func testTheGuideListsExactlyWhatFits() {
        for owned in [home, [.bodyweight], Set(ExerciseEquipment.allCases)] {
            let guide = CoachWorkout.guide(equipment: owned)
            for e in ExerciseCatalog.all {
                XCTAssertEqual(guide.contains(" \(e.id)("), e.isAvailable(with: owned), e.id)
            }
            XCTAssertLessThan(guide.count, 6_000, "it goes out with every question")
        }
    }

    /// The example in the guide is what models copy, so it has to parse.
    func testTheGuidesOwnExampleParses() {
        let parts = CoachWorkout.parts(of: CoachWorkout.guide(equipment: home), equipment: home)
        XCTAssertTrue(parts.contains { if case .workout(let w) = $0 { return w.lines.map(\.id) == ["gobletSquat"] } else { return false } })
    }
}
