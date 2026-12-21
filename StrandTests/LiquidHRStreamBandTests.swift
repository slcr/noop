import XCTest
import CoreGraphics
import WhoopProtocol
@testable import Strand

/// Unit tests for the rolling last-minute live-HR buffer on `LiveState` and the normalized
/// `LiquidRender.HRStreamBand` streamgraph + `ThreadPlot` mapping behind `LiquidThread`.
@MainActor
final class LiquidHRStreamBandTests: XCTestCase {

    // MARK: - LiveState rolling trail

    func testRecordLiveHrTrailThrottlesAndPrunesToRetainWindow() {
        let state = LiveState()
        let t0: TimeInterval = 10_000

        state.recordLiveHrTrail(bpm: 64, at: t0)
        state.recordLiveHrTrail(bpm: 66, at: t0 + 0.3) // within 0.8s -> replaces last point
        XCTAssertEqual(state.liveHrTrail.count, 1)
        XCTAssertEqual(state.liveHrTrail[0].bpm, 66)

        state.recordLiveHrTrail(bpm: 68, at: t0 + 1.0)
        XCTAssertEqual(state.liveHrTrail.count, 2)

        // Advance past retain window (120 s): oldest entries drop.
        let tLater = t0 + LiveState.liveHrRetainSeconds + 5
        state.recordLiveHrTrail(bpm: 72, at: tLater)
        XCTAssertEqual(state.liveHrTrail.count, 1)
        XCTAssertEqual(state.liveHrTrail[0].bpm, 72)
    }

    func testSeedLiveHrTrailMergesPersistedAndKeepsInMemoryOverride() {
        let state = LiveState()
        let now: TimeInterval = 20_000
        state.recordLiveHrTrail(bpm: 75, at: now - 5)

        let dbSamples = [
            HRSample(ts: Int(now - 200), bpm: 50), // too old -> ignored
            HRSample(ts: Int(now - 30), bpm: 62),
            HRSample(ts: Int(now - 5), bpm: 60),   // same second as in-memory -> in-memory wins
            HRSample(ts: Int(now - 2), bpm: 71),
        ]
        state.seedLiveHrTrail(samples: dbSamples, now: now)

        XCTAssertEqual(state.liveHrTrail.map(\.bpm), [62, 75, 71])
    }

    func testLiveHrTrailSnapshotAdvancesSteadyHeartRateAndClearsOnDisconnect() {
        let state = LiveState()
        state.connected = true
        state.heartRate = 70
        let t0 = state.liveHrTrail.last?.ts ?? Date().timeIntervalSince1970
        XCTAssertEqual(state.liveHrTrail.count, 1)

        let snap = state.liveHrTrailSnapshot(now: t0 + 2.0)
        XCTAssertEqual(snap.count, 2)
        XCTAssertEqual(snap.last?.bpm, 70)

        state.clearLiveHeartRate()
        XCTAssertTrue(state.liveHrTrail.isEmpty)

        state.recordLiveHrTrail(bpm: 74, at: t0 + 3.0)
        XCTAssertEqual(state.liveHrTrail.count, 1)
        state.clearBiometrics()
        XCTAssertTrue(state.liveHrTrail.isEmpty)
    }

    // MARK: - HRStreamBand math & normalization

    func testRollingBandProducesOrderedEnvelopeAndExactMedian() throws {
        let values = (0..<60).map { i in 70.0 + 12.0 * sin(Double(i) / 6.0) }
        let band = try XCTUnwrap(LiquidRender.HRStreamBand.rolling(values: values))

        XCTAssertEqual(band.low.count, values.count)
        XCTAssertEqual(band.high.count, values.count)
        for i in 0..<values.count {
            XCTAssertLessThanOrEqual(band.low[i], band.high[i], "low > high at \(i)")
        }
        let sorted = values.sorted()
        let expectedMedian = (sorted[29] + sorted[30]) / 2.0
        XCTAssertEqual(band.median, expectedMedian, accuracy: 1e-9)
        XCTAssertGreaterThan(band.high.max()! - band.low.min()!, 5.0)
    }

    func testFromBucketsRespectsGapRunsWithoutBleedingAcrossGaps() throws {
        let values = [60.0, 62.0, 120.0, 124.0]
        let mins   = [55.0, 56.0, 110.0, 112.0]
        let maxs   = [65.0, 68.0, 130.0, 134.0]
        let segments = ["seg0", "seg0", "seg1", "seg1"]

        let band = try XCTUnwrap(
            LiquidRender.HRStreamBand.fromBuckets(values: values, mins: mins, maxs: maxs, segments: segments)
        )
        // Run 0 must stay inside [55, 68] and never be pulled up by Run 1's 110..134.
        XCTAssertLessThanOrEqual(band.high[1], 68.0)
        // Run 1 must stay inside [110, 134] and never be pulled down by Run 0's 55..68.
        XCTAssertGreaterThanOrEqual(band.low[2], 110.0)
    }

    func testThreadPlotNormalizesBandInsideBoundsAndCentersFlatTrace() throws {
        let size = CGSize(width: 300, height: 92)
        // Narrow 2 bpm trace should be vertically centered rather than pinned to the bottom edge.
        let calm = [70.0, 71.0, 72.0, 71.0, 70.0]
        let calmBand = try XCTUnwrap(LiquidRender.HRStreamBand.rolling(values: calm))
        let calmPlot = LiquidRender.ThreadPlot(size: size, values: calm, band: calmBand)
        XCTAssertEqual(calmPlot.y(71.0), size.height / 2, accuracy: 0.5)

        // Wide bucket band wider than the mean values must still fit strictly inside [pad, height - pad].
        let means = [70.0, 75.0, 72.0]
        let mins  = [52.0, 60.0, 58.0]
        let maxs  = [95.0, 110.0, 88.0]
        let wideBand = try XCTUnwrap(LiquidRender.HRStreamBand.fromBuckets(values: means, mins: mins, maxs: maxs))
        let widePlot = LiquidRender.ThreadPlot(size: size, values: means, band: wideBand)
        for v in means + wideBand.low + wideBand.high + [wideBand.median] {
            let y = widePlot.y(v)
            XCTAssertGreaterThanOrEqual(y, LiquidRender.ThreadPlot.pad - 1e-6)
            XCTAssertLessThanOrEqual(y, size.height - LiquidRender.ThreadPlot.pad + 1e-6)
        }
    }
}
