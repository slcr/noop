import XCTest
import Foundation
import StrandAnalytics
@testable import Strand

/// #127 manual HRV snapshot — pins the pure view helpers that turn an `HRVResult` into the
/// read-out: the mean-HR derivation from the mean NN interval and the null-safe formatter. The
/// capture/analysis maths themselves live in (and are tested by) `HRVAnalyzer`; this only covers
/// the presentation logic the snapshot view adds on top.
final class HRVSnapshotViewTests: XCTestCase {

    // MARK: - meanHR (60000 / meanNN)

    func testMeanHRConvertsMeanNNToBPM() {
        // 1000 ms mean NN → exactly 60 bpm.
        XCTAssertEqual(HRVSnapshotView.meanHR(meanNN: 1000)!, 60, accuracy: 1e-9)
        // 800 ms → 75 bpm.
        XCTAssertEqual(HRVSnapshotView.meanHR(meanNN: 800)!, 75, accuracy: 1e-9)
    }

    func testMeanHRIsNilForMissingOrNonPositiveNN() {
        XCTAssertNil(HRVSnapshotView.meanHR(meanNN: nil))
        XCTAssertNil(HRVSnapshotView.meanHR(meanNN: 0))
        XCTAssertNil(HRVSnapshotView.meanHR(meanNN: -5))
    }

    // MARK: - format

    func testFormatRendersEmDashForNil() {
        XCTAssertEqual(HRVSnapshotView.format(nil, "%.0f"), "—")
    }

    func testFormatRoundsToTheGivenPrecision() {
        XCTAssertEqual(HRVSnapshotView.format(42.4, "%.0f"), "42")
        XCTAssertEqual(HRVSnapshotView.format(42.6, "%.0f"), "43")
    }

    // MARK: - Capture window (monotonic deadline)

    func testRemainingSecondsDerivesFromElapsedTime() {
        XCTAssertEqual(HRVSnapshotView.remainingSeconds(elapsedMs: 0), 60)
        XCTAssertEqual(HRVSnapshotView.remainingSeconds(elapsedMs: 1_000), 59)
        XCTAssertEqual(HRVSnapshotView.remainingSeconds(elapsedMs: 59_999), 1)
        XCTAssertEqual(HRVSnapshotView.remainingSeconds(elapsedMs: 60_000), 0)
    }

    func testACallbackDelayedPastTheDeadlineFinishesImmediately() {
        // A delayed callback at 75 s jumps to done — no decrementing a stale counter.
        XCTAssertEqual(HRVSnapshotView.remainingSeconds(elapsedMs: 75_000), 0)
    }

    func testIngestWindowClosesExactlyAtTheDeadline() {
        XCTAssertTrue(HRVSnapshotView.captureWindowOpen(elapsedMs: 0))
        XCTAssertTrue(HRVSnapshotView.captureWindowOpen(elapsedMs: 59_999))
        XCTAssertFalse(HRVSnapshotView.captureWindowOpen(elapsedMs: 60_000))
        XCTAssertFalse(HRVSnapshotView.captureWindowOpen(elapsedMs: 75_000))
    }

    // MARK: - Beat trace

    func testBeatTraceKeepsEveryBeatAndGreysOutTheDroppedOne() {
        var rr = Array(repeating: 1000, count: 30)
        rr[10] = 500                    // far off its neighbours, so the cleaning drops it
        let beats = HRVBeatTrace.beats(from: rr)
        XCTAssertEqual(beats.count, 30)
        XCTAssertEqual(beats.indices.filter { !beats[$0].isUsed }, [10])
        XCTAssertEqual(beats.last!.time, 29.5, accuracy: 1e-9)
        XCTAssertEqual(beats.filter(\.isUsed).count, HRVAnalyzer.analyze(rawRR: rr.map(Double.init)).nClean)
    }

    func testBeatTraceKeepsPaceWhenTheStrapSkipsBeats() {
        // Two beats in, then nothing for five seconds. Small delays leave the real spacing alone.
        let beats = HRVBeatTrace.beats(from: [1000, 1000, 1000, 1000], arrivals: [1, 2.4, 8, 9])
        XCTAssertEqual(beats.map(\.time), [1, 2, 8, 9])
    }

    func testBeatTraceDoesNotZoomInOnASteadyHeart() {
        XCTAssertEqual(HRVBeatTrace.halfRange([1000, 1005, 995], center: 1000), 120)
        XCTAssertEqual(HRVBeatTrace.halfRange([800, 1200], center: 1000), 220, accuracy: 1e-9)
    }

    // MARK: - Snapshot constants

    func testSnapshotKeyAndSourceAreStable() {
        // These strings are the cross-platform contract for the saved metric series; if either
        // changes.
        XCTAssertEqual(HRVSnapshot.metricKey, "hrv_snapshot")
        XCTAssertEqual(HRVSnapshot.sourceId, "manual-hrv")
    }
}
