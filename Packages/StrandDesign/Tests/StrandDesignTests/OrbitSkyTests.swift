import XCTest
@testable import StrandDesign

final class OrbitSkyTests: XCTestCase {
    func testMorningMatchesOrbitAndMidnightWraps() {
        XCTAssertEqual(OrbitHues.at(hour: 10), OrbitHues(center: 374, right: 298, left: 429))
        XCTAssertEqual(OrbitHues.at(hour: 0), OrbitHues.at(hour: 24))
        XCTAssertNotEqual(OrbitHues.at(hour: 10), OrbitHues.at(hour: 13))
        XCTAssertNotEqual(OrbitHues.at(hour: 13), OrbitHues.at(hour: 18.5))
    }

    func testHueChangesSmoothlyAcrossEveryMinuteIncludingRedAndMidnight() {
        var previous = OrbitHues.at(hour: 0)
        for minute in 1...1440 {
            let hues = OrbitHues.at(hour: Double(minute) / 60)
            for key in [\OrbitHues.center, \.right, \.left] {
                XCTAssertLessThan(abs(hues[keyPath: key] - previous[keyPath: key]), 1.5)
            }
            previous = hues
        }
    }
}
