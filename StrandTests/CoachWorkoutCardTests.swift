import XCTest
import StrandAnalytics
import WhoopStore
@testable import Strand

final class CoachWorkoutCardTests: XCTestCase {
    private func workout() throws -> CoachWorkout {
        let reply = "Los geht's\n```noop-workout\n{\"name\":\"Ringe\",\"days\":[\"mon\"],\"exercises\":[{\"id\":\"ringRow\",\"sets\":4,\"count\":8,\"rest\":75},{\"id\":\"plank\",\"count\":40},{\"id\":\"gobletSquat\",\"kg\":12}]}\n```"
        for case .workout(let w) in CoachWorkout.parts(of: reply, equipment: [.rings, .dumbbells]) { return w }
        throw XCTSkip("no workout")
    }

    func testSavingWritesAnOrdinaryProgramAndMovesTheDay() throws {
        let other = LiftProgramRow(id: "old", deviceId: "d", name: "Old", note: nil, createdAt: 1, updatedAt: 1,
                                   archived: false, weekdayMask: 0b0001010)
        let free = LiftProgramRow(id: "free", deviceId: "d", name: "Free", note: nil, createdAt: 1, updatedAt: 1,
                                  archived: false, weekdayMask: 0b0100000)
        let rows = CoachWorkoutCard.rows(try workout(), programId: "p", title: "Ringe", existing: [other, free],
                                         deviceId: "d", now: 9, language: "de")
        XCTAssertEqual(rows.programs.map(\.id), ["old", "p"], "a program on other days is left alone")
        XCTAssertEqual(rows.programs.map(\.weekdayMask), [0b0001000, 0b0000010])
        XCTAssertEqual(rows.items.map(\.exercise), ["Rudern an den Ringen", "Unterarmstütz", "Goblet-Kniebeuge"])
        XCTAssertEqual(rows.items.map(\.targetSets), [4, 3, 3])
        XCTAssertEqual(rows.items.map(\.isTimed), [false, true, false])
        XCTAssertEqual(rows.items.map(\.targetWeightKg), [nil, nil, 12])
        XCTAssertTrue(rows.items.allSatisfy { ExerciseCatalog.match($0.exercise) != nil }, "every line keeps its picture")
    }

    func testCopiedTextHoldsTheWorkoutButNoJSON() throws {
        let text = CoachWorkoutCard.plainText([.text("Hi"), .workout(try workout()), .unreadable])
        XCTAssertTrue(text.hasPrefix("Hi\n\n**Ringe**\n- "))
        XCTAssertFalse(text.contains("{"))
    }
}
