import XCTest
@testable import StrandDesign

final class OKLCHTests: XCTestCase {
    func testRoundTripsThroughSRGB() {
        for (r, g, b) in [(0.2, 0.75, 0.95), (0.92, 0.01, 0.35), (0.5, 0.5, 0.5), (1.0, 0.45, 0.13)] {
            let back = OKLCH(red: r, green: g, blue: b).sRGB
            XCTAssertEqual(back.r, r, accuracy: 0.002)
            XCTAssertEqual(back.g, g, accuracy: 0.002)
            XCTAssertEqual(back.b, b, accuracy: 0.002)
        }
    }

    func testRampStartIsLighterKeepsItsHueAndStaysInGamut() {
        for (r, g, b) in [(0.01, 0.56, 0.75), (0.92, 0.01, 0.35), (0.47, 0.33, 0.89), (0.92, 0.39, 0.11)] {
            let tint = OKLCH(red: r, green: g, blue: b), start = tint.rampStart
            XCTAssertGreaterThan(start.l, tint.l + 0.1)
            XCTAssertEqual(start.h, tint.h, accuracy: 0.001)
            XCTAssertGreaterThan(start.c, 0.05)
            XCTAssertTrue(start.linearRGB.allSatisfy { (-0.002...1.002).contains($0) })
        }
    }

    func testAGreyStaysGrey() {
        XCTAssertLessThan(OKLCH(red: 0.4, green: 0.4, blue: 0.4).rampStart.c, 0.006)
    }

    func testScoreStepsStayInGamutAndKeepTheirInkReadable() {
        for ramp in [ScoreSteps.charge, .effort, .rest] {
            XCTAssertEqual(ramp.steps.count, 4)
            for colour in ramp.steps.flatMap({ [$0.light, $0.dark] }) {
                XCTAssertTrue(colour.linearRGB.allSatisfy { (-0.002...1.002).contains($0) }, "\(colour)")
                XCTAssertGreaterThanOrEqual(colour.contrast(with: colour.ink), 4.5, "\(colour)")
            }
        }
    }

    func testEffortAndRestStepEvenlyInLightness() {
        for ramp in [ScoreSteps.effort, .rest] {
            for (from, to) in zip(ramp.steps, ramp.steps.dropFirst()) {
                XCTAssertEqual(from.light.l - to.light.l, 0.105, accuracy: 0.03)
                XCTAssertEqual(to.dark.l - from.dark.l, 0.12, accuracy: 0.02)
            }
        }
    }
}
