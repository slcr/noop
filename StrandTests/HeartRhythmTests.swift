import XCTest
@testable import Strand

final class HeartRhythmTests: XCTestCase {
    func testWithoutIntervalsItKeepsTheHeartRatesPace() {
        var rhythm = HeartRhythm()
        for step in 0...40 { rhythm.advance(to: 100 + Double(step) / 10, bpm: 60) }
        XCTAssertEqual(rhythm.beats.count, 5)
        XCTAssertEqual(rhythm.beats[0] - rhythm.beats[1], 1, accuracy: 0.001)
    }

    func testMeasuredIntervalsSetTheGapsInOrder() {
        var rhythm = HeartRhythm()
        rhythm.receive([900, 1100])
        for step in 0...21 { rhythm.advance(to: 100 + Double(step) / 10, bpm: 60) }
        XCTAssertEqual(rhythm.beats.count, 3)
        XCTAssertEqual(rhythm.beats[1] - rhythm.beats[2], 0.9, accuracy: 0.001)
        XCTAssertEqual(rhythm.beats[0] - rhythm.beats[1], 1.1, accuracy: 0.001)
    }

    func testAMissedBeatInTheDataIsSkipped() {
        var rhythm = HeartRhythm()
        rhythm.receive([2000, 0, 950])
        rhythm.advance(to: 100, bpm: 60)
        XCTAssertEqual(rhythm.gap, 0.95, accuracy: 0.001)
    }

    func testNoHeartRateStopsItAndALongPauseStartsFresh() {
        var rhythm = HeartRhythm()
        rhythm.advance(to: 100, bpm: 60)
        rhythm.advance(to: 500, bpm: 60)
        XCTAssertEqual(rhythm.beats, [500])
        rhythm.advance(to: 501, bpm: nil)
        XCTAssertTrue(rhythm.beats.isEmpty)
    }
}
