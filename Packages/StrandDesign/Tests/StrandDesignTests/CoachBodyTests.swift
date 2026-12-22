import SwiftUI
import XCTest
@testable import StrandDesign

final class CoachBodyTests: XCTestCase {
    private let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
    private func bounds(_ p: CoachPersonality, _ pose: CoachPose = CoachPose()) -> CGRect {
        CoachBody(p, pose).path(in: rect).boundingRect
    }

    func testEveryBodyStandsOnTheGroundInsideItsFrame() {
        for p in CoachPersonality.allCases {
            let rest = bounds(p)
            XCTAssertEqual(rest.maxY, 100, accuracy: 0.5)
            XCTAssertGreaterThanOrEqual(rest.minX, -0.5)
            XCTAssertLessThanOrEqual(rest.maxX, 100.5)
            for pose in [CoachPose(lean: 0.95), CoachPose(stretch: 0.7), CoachPose(stretch: -0.7), .resting(.tired)] {
                XCTAssertEqual(bounds(p, pose).maxY, 100, accuracy: 0.5, "a pose never sinks into the ground")
            }
        }
    }

    func testPosesReadApart() {
        for p in CoachPersonality.allCases {
            let rest = bounds(p)
            XCTAssertLessThan(bounds(p, .resting(.tired)).height, rest.height * 0.85)
            XCTAssertGreaterThan(bounds(p, CoachPose(stretch: 0.7)).height, rest.height * 1.1)
            XCTAssertGreaterThan(bounds(p, CoachPose(lean: 0.95)).maxX, rest.maxX)
        }
    }
}
