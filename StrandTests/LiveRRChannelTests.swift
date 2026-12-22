import XCTest
@testable import Strand

/// A WHOOP 5 sends each beat on the standard profile and again, about a second later, in its realtime frames.
@MainActor
final class LiveRRChannelTests: XCTestCase {
    private let start = ContinuousClock.now

    func testTheDelayedRealtimeCopyIsNotCountedAgain() {
        let live = LiveState()
        let beats = [908, 971, 690, 1615, 856, 926]
        for (second, beat) in beats.enumerated() {
            live.setRRIntervals([beat], from: .standard, at: start + .seconds(second))
            if second > 0 {
                live.setRRIntervals([beats[second - 1]], from: .realtime, at: start + .seconds(second) + .milliseconds(40))
            }
        }
        XCTAssertEqual(live.rrRecent, beats)
        XCTAssertEqual(live.rrSeq, beats.count)
        XCTAssertEqual(live.rr, [926])
    }

    func testRealtimeFeedsBeatsWhenItIsTheOnlyChannel() {
        let live = LiveState()
        for second in 0..<3 { live.setRRIntervals([900 + second], from: .realtime, at: start + .seconds(second)) }
        XCTAssertEqual(live.rrRecent, [900, 901, 902])
    }

    func testRealtimeTakesOverOnceTheStandardProfileGoesQuiet() {
        let live = LiveState()
        live.setRRIntervals([900], from: .standard, at: start)
        live.setRRIntervals([900], from: .realtime, at: start + .seconds(1))
        live.setRRIntervals([950], from: .realtime, at: start + .seconds(10))
        XCTAssertEqual(live.rrRecent, [900, 950])
    }
}
