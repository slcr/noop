import SwiftUI
import Foundation
import StrandDesign
import StrandAnalytics
import WhoopStore

/// Manual HRV snapshot — "Take an HRV reading" (#127).
///
/// A short, deliberate seated capture: the user sits still and breathes normally while the strap's
/// live R-R intervals (the reliable 0x2A37 stream) accumulate for ~60 s. We then run the full
/// HRVAnalyzer cleaning pipeline (range filter → Malik ectopic rejection → ≥minBeats) and surface the
/// headline RMSSD plus SDNN, mean HR and the beats used. Saving banks the RMSSD as a single point in
/// the generic metric series ("hrv_snapshot", source "manual-hrv") so it sits beside every other
/// source for the explorer/trends.
///
/// The live ingest uses the shared `onRRPackets` observer; the capture buffer is uncapped (unlike
/// Breathe's rolling 30) because the analysis wants every clean beat. The window is a monotonic
/// 60-second deadline — countdown display and ingest cutoff both derive from it.
struct HRVSnapshotView: View {

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    /// Optional dismissal hook when presented as a sheet (Live → "Take an HRV reading").
    var onClose: (() -> Void)? = nil

    /// Where the live R-R comes from, so the caveat is honest (#537): a WHOOP 5/MG derives it from the optical
    /// pulse signal (noisier), a WHOOP 4 measures it electrically.
    @AppStorage("selectedWhoopModel") private var strapModel = WhoopModel.whoop4.rawValue
    private var source: SpotHrvReading.Source {
        WhoopModel(rawValue: strapModel) == .whoop5mg ? .opticalPPG : .chestStrap
    }

    // MARK: - Capture phase

    private enum Phase: Equatable {
        case idle           // not yet started (or finished and reset)
        case capturing      // accumulating R-R, counting down
        case done           // analysis complete — showing the result
    }

    /// Length of a capture in seconds. Long enough to collect ≥minBeats clean intervals at a resting
    /// rate (≈60 beats at 60 bpm) with headroom for ectopic/range rejection.
    static let captureSeconds = 60

    // MARK: - State

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var phase: Phase = .idle

    /// Every R-R interval (ms) collected during the active capture window — uncapped on purpose; the
    /// analyzer wants the whole window.
    @State private var captureBuffer: [Int] = []
    /// When each of them came in, in seconds since the start.
    @State private var captureArrivals: [Double] = []
    @State private var secondsRemaining = HRVSnapshotView.captureSeconds

    /// Monotonic start of the active capture — the single time base for the countdown display, the
    /// ingest cutoff, and the finish deadline. Nil outside a capture.
    @State private var captureStart: ContinuousClock.Instant? = nil

    /// Live RMSSD over the beats gathered so far (a running indicator while capturing; the final
    /// figure comes from the cleaned `HRVAnalyzer.analyze`).
    @State private var runningRMSSD: Double? = nil

    /// The completed analysis (nil until `.done`).
    @State private var result: HRVAnalyzer.HRVResult? = nil

    /// True when the last capture held more beat time than it lasted, so beats were counted twice.
    @State private var overCounted = false

    /// Whether the just-finished snapshot has been saved (drives the Save button → "Saved").
    @State private var saved = false

    /// What this wearer's HRV usually is. nil until enough readings or nights are known.
    @State private var usual: SpotHrvReading.Usual? = nil
    /// Earlier days with a saved reading.
    @State private var earlierReadings = 0

    /// Set only by the screenshot fixtures: they show a fixed reading and never touch the strap.
    private var isDemo = false


    private var bonded: Bool { live.bonded }

    #if DEBUG
    /// Read-only fixtures for reviewing the screen without a strap. The figures come from the same analysis
    /// as a real reading.
    static func demoResult(usual: SpotHrvReading.Usual?) -> some View {
        var screen = HRVSnapshotView()
        screen.isDemo = true
        screen._usual = State(initialValue: usual)
        screen._earlierReadings = State(initialValue: 2)
        let rr = demoBeats
        screen._phase = State(initialValue: .done)
        screen._captureBuffer = State(initialValue: rr)
        screen._result = State(initialValue: HRVAnalyzer.analyze(rawRR: rr.map(Double.init)))
        return screen.disabled(true)
    }

    static var demoCapture: some View {
        var screen = HRVSnapshotView()
        screen.isDemo = true
        let rr = Array(demoBeats.prefix(38))
        screen._phase = State(initialValue: .capturing)
        screen._captureBuffer = State(initialValue: rr)
        screen._secondsRemaining = State(initialValue: 24)
        screen._runningRMSSD = State(initialValue: HRVAnalyzer.rmssdRaw(rr.map(Double.init)))
        return screen.disabled(true)
    }

    /// About a minute of resting beats that speed up and slow down with the breath, plus one stray beat.
    private static let demoBeats: [Int] = (0..<63).map { i in
        if i == 44 { return 610 }
        let beat = Double(i)
        return Int(940 + 58 * sin(beat * 2 * .pi / 5.3) + 26 * sin(beat / 6.5) + 14 * sin(beat * 2.4))
    }
    #endif

    var body: some View {
        ScreenScaffold(title: "HRV Reading",
                       topBackground: liquidScaffoldSky(height: 460), topBackgroundScrollHeight: 460, trailing: {
                           InfoButton(title: "What HRV tells you", symbol: "waveform.path.ecg", tint: NoopVisualStyle.iconViolet,
                                      paragraphs: ["Higher than your usual often means rested and relaxed. Lower often means stress, tiredness, alcohol or an illness on its way. HRV differs a lot from person to person, so only compare it with your own.",
                                                   "SDNN is how much the gaps vary over the whole minute. Beats is how many were clean enough to count.",
                                                   "A 60-second snapshot of your beat-to-beat (R-R) intervals from the strap, cleaned (range and ectopic-beat filtering) before computing RMSSD the same way your overnight HRV is computed.",
                                                   "A dot's height is the time since the beat before it. Grey dots are beats that were left out, such as an extra or a missed one."],
                                      note: "\(SpotHrvReading.caveatFor(source))")
                       }) {
            statusRow
            readingCard
            controlRow
        }
        // rrSeq-keyed: equal consecutive packets both count (see RRPacketObserver.swift).
        .onRRPackets(live) { rr in
            ingest(rr)
        }
        // Runs once per capture and lives with the screen. A timer stored in the view would start over each time
        // the Live screen underneath redraws, which is about once a second.
        .task(id: captureStart) { await countDown() }
        // Again at every phase, so a finished reading is compared with the latest history.
        .task(id: phase) { await loadUsual() }
        // The strap sends its beats only while something asks for the live stream.
        .onAppear { if !isDemo { model.startRealtimeHR() } }
        .onChangeCompat(of: live.bonded) { _ in model.rearmRealtimeIfWanted() }
        .onDisappear {
            if !isDemo { model.stopRealtimeHR() }
            ScreenIdle.keepAwake(false)
        }
    }

    // MARK: - Status row

    private var statusRow: some View {
        HStack(spacing: 10) {
            switch phase {
            case .idle:
                StatePill("Ready", tone: .neutral)
            case .capturing:
                StatePill("Capturing", tone: .accent, pulsing: true)
            case .done:
                if result?.rmssd != nil {
                    StatePill("Reading complete", tone: .positive, showsDot: true)
                } else {
                    StatePill("Reading incomplete", tone: .warning, showsDot: true)
                }
            }

            if bonded {
                StatePill("Strap live", tone: .positive, showsDot: true)
            } else {
                StatePill("Not connected", tone: .warning, showsDot: true)
            }

            Spacer()

            if let close = onClose {
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(StrandFont.glyph(18))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close HRV reading")
            }
        }
    }

    // MARK: - Reading card

    @ViewBuilder private var readingCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                if !failed { HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space2) {
                    Text(headlineValue)
                        .font(StrandFont.number(56))
                        .foregroundStyle(phase == .done ? HRVBeatTrace.ink(scheme).tip : StrandPalette.textPrimary)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy, value: headlineValue)
                    Text(headlineUnit)
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer(minLength: 0)
                    if phase == .capturing {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(captureBuffer.count) beats")
                            if let runningRMSSD { Text("RMSSD \(Int(runningRMSSD.rounded())) ms") }
                        }
                        .font(StrandFont.captionNumber)
                        .foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(readingAccessibilityLabel) }

                if phase == .done, let rmssd = result?.rmssd { verdict(rmssd) }

                let trace = HRVBeatTrace.beats(from: captureBuffer, arrivals: captureArrivals)
                HRVBeatTrace(beats: trace, duration: traceDuration(trace),
                             isLive: phase == .capturing)
                    .frame(height: 168)

                Text("Each dot is a heartbeat. The more they bounce, the higher your HRV.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if phase == .done, let result {
                    Divider()
                    resultDetails(result)
                }
            }
        }
        // A failed reading already says why, and what to do, inside the card.
        if !failed {
            Text(instruction)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Verdict

    @ViewBuilder
    private func verdict(_ rmssd: Double) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            if let usual {
                let level = SpotHrvReading.level(rmssd, in: usual.range)
                VitalRangeVerdict(Self.verdictTitle(level, basis: usual.basis), value: rmssd, range: usual.range)
                verdictText(Self.verdictMeaning(level, basis: usual.basis))
            } else {
                let missing = max(1, SpotHrvReading.minUsualReadings - earlierReadings)
                Text("Not sure yet what is usual for you")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                verdictText(String(localized: "HRV is personal, so there is no good number for everyone. Days with a saved reading still needed: \(missing)."))
            }
        }
    }

    private func verdictText(_ text: String) -> some View {
        Text(text)
            .font(StrandFont.subhead)
            .foregroundStyle(StrandPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    static func verdictTitle(_ level: SpotHrvReading.Level, basis: SpotHrvReading.Usual.Basis) -> String {
        switch (basis, level) {
        case (.readings, .below):  return String(localized: "Lower than your usual")
        case (.readings, .within): return String(localized: "Normal for you")
        case (.readings, .above):  return String(localized: "Higher than your usual")
        case (.nights, .below):    return String(localized: "Lower than your nights")
        case (.nights, .within):   return String(localized: "In line with your nights")
        case (.nights, .above):    return String(localized: "Higher than your nights")
        }
    }

    static func verdictMeaning(_ level: SpotHrvReading.Level, basis: SpotHrvReading.Usual.Basis) -> String {
        switch (level, basis) {
        case (.below, .readings):
            return String(localized: "Often stress, tiredness or alcohol. A single low reading is no reason to worry.")
        case (.below, .nights):
            return String(localized: "That is common: HRV is often lower sitting up than asleep. Save readings on \(SpotHrvReading.minUsualReadings) days for a fairer comparison.")
        case (.within, _):
            return String(localized: "Nothing stands out. Your body is about as relaxed as it usually is.")
        case (.above, _):
            return String(localized: "Often a good sign: you are likely relaxed and rested.")
        }
    }

    /// Nights use the same range the Health screen shows for HRV.
    private func loadUsual() async {
        if isDemo { return }
        let today = Repository.dayString(Date())
        let readings = await model.repo.series(key: HRVSnapshot.metricKey, source: HRVSnapshot.sourceId, days: 90)
            .filter { $0.day < today }.map(\.value)
        let nights = BodyVitalSigns.readings(sourceRows: model.repo.vitalMetricRows, temperatureUnit: .celsius)
            .first { $0.key == "hrv" && $0.source != .appleHealth }?.banding   // Apple's HRV is SDNN
        earlierReadings = readings.count
        usual = SpotHrvReading.usual(readings: readings, nights: nights)
    }

    /// The trace fills up over the capture; a finished one is as wide as the beats it holds.
    private func traceDuration(_ trace: [HRVBeatTrace.Beat]) -> Double {
        let end = trace.last?.time ?? 0
        return phase == .done ? end : max(Double(Self.captureSeconds), end)
    }

    private var failed: Bool { phase == .done && result?.rmssd == nil }

    private var headlineValue: String {
        switch phase {
        case .idle:
            return String(Self.captureSeconds)
        case .capturing:
            return String(secondsRemaining)
        case .done:
            return result?.rmssd.map { String(format: "%.0f", $0) } ?? "—"
        }
    }

    private var headlineUnit: String {
        switch phase {
        case .idle:      return String(localized: "seconds")
        case .capturing: return String(localized: "seconds left")
        case .done:      return "ms RMSSD"
        }
    }

    private var instruction: String {
        switch phase {
        case .idle:
            return bonded
                ? String(localized: "Sit still and breathe normally. Tap below to take a 60-second reading.")
                : String(localized: "Connect your strap on the Live screen to take a reading.")
        case .capturing:
            return String(localized: "Sit still, breathe normally. Keep your wrist relaxed and steady.")
        case .done:
            return saved ? String(localized: "Saved") : String(localized: "Save this reading to keep it in your trends.")
        }
    }

    private var readingAccessibilityLabel: String {
        switch phase {
        case .idle:      return String(localized: "HRV reading not started")
        case .capturing: return String(localized: "Capturing. \(secondsRemaining) seconds remaining, \(captureBuffer.count) beats collected.")
        case .done:
            return result?.rmssd.map { String(localized: "RMSSD \(Int($0.rounded())) milliseconds") } ?? String(localized: "Reading incomplete")
        }
    }

    // MARK: - Controls

    private var controlRow: some View {
        HStack(spacing: 12) {
            Button {
                phase == .capturing ? cancel() : start()
            } label: {
                Label(primaryLabel, icon: primaryIcon)
            }
            .buttonStyle(NoopButtonStyle(phase == .capturing ? .destructive : .primary, fullWidth: true))
            .disabled(!bonded && phase != .capturing)
            .help(bonded
                  ? "Take a 60-second seated HRV reading from the live R-R stream."
                  : "Connect your strap first. The reading needs the live R-R stream.")

            if phase == .done, let r = result, r.rmssd != nil {
                Button {
                    save(r)
                } label: {
                    Label(saved ? "Saved" : "Save", icon: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                }
                .buttonStyle(NoopButtonStyle(.secondary))
                .disabled(saved)
            }
        }
    }

    private var primaryLabel: String {
        switch phase {
        case .idle:      return String(localized: "Take an HRV reading")
        case .capturing: return String(localized: "Cancel")
        case .done:      return String(localized: "Measure again")
        }
    }

    private var primaryIcon: String {
        phase == .capturing ? "stop.fill" : "waveform.path.ecg"
    }

    // MARK: - Result

    @ViewBuilder
    private func resultDetails(_ result: HRVAnalyzer.HRVResult) -> some View {
        if result.rmssd == nil {
            HStack(spacing: 10) {
                Image(icon: "exclamationmark.triangle.fill")
                    .foregroundStyle(StrandPalette.statusWarning)
                    .accessibilityHidden(true)
                Text(overCounted
                     ? "Some beats were counted twice, so there is no result. Please try again."
                     : "Not enough clean beats. Sit still and try again. \(result.nClean) of \(result.nInput) beats survived filtering (need \(HRVAnalyzer.minBeats)).")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: NoopMetrics.space2)],
                      spacing: NoopMetrics.space2) {
                metricTile("SDNN", Self.format(result.sdnn, "%.0f"), "ms")
                metricTile(String(localized: "Mean HR"), Self.format(Self.meanHR(meanNN: result.meanNN), "%.0f"), "bpm")
                metricTile(String(localized: "Beats"), "\(result.nClean)", String(localized: "used"))
            }
        }
    }

    private func metricTile(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).strandOverline()
            Spacer(minLength: 6)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(StrandFont.number(24))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Capture control

    private func start() {
        guard bonded else { return }
        captureStart = ContinuousClock().now
        phase = .capturing
        captureBuffer.removeAll()
        captureArrivals.removeAll()
        secondsRemaining = Self.captureSeconds
        runningRMSSD = nil
        result = nil
        overCounted = false
        saved = false
        ScreenIdle.keepAwake(true)      // hold the screen awake through the hands-still capture (no-op on macOS)
    }

    private func cancel() {
        phase = .idle
        captureStart = nil
        captureBuffer.removeAll()
        captureArrivals.removeAll()
        secondsRemaining = Self.captureSeconds
        runningRMSSD = nil
        ScreenIdle.keepAwake(false)
    }

    /// Milliseconds of monotonic time since the capture started (nil outside a capture).
    private func captureElapsedMs() -> Int? {
        guard let start = captureStart else { return nil }
        let c = (ContinuousClock().now - start).components
        return Int(c.seconds) * 1000 + Int(c.attoseconds / 1_000_000_000_000_000)
    }

    /// Ticks on every full second of the capture.
    private func countDown() async {
        guard let start = captureStart else { return }
        for second in 1...Self.captureSeconds {
            try? await Task.sleep(until: start + .seconds(second), tolerance: .milliseconds(10), clock: .continuous)
            guard !Task.isCancelled, phase == .capturing else { return }
            tick()
        }
    }

    /// Derive the countdown from the monotonic clock — a late timer fire jumps to the correct
    /// remaining value instead of stretching the window (the old per-callback decrement did).
    private func tick() {
        guard let ms = captureElapsedMs() else { return }
        secondsRemaining = Self.remainingSeconds(elapsedMs: ms)
        if secondsRemaining == 0 {
            finish()
        }
    }

    /// End the capture and run the full cleaning analysis over everything collected.
    private func finish() {
        ScreenIdle.keepAwake(false)
        let captureMs = captureElapsedMs() ?? Self.captureSeconds * 1000
        captureStart = nil
        let raw = captureBuffer.map(Double.init)
        // A capture whose collected beat time exceeds the wall clock it ran for held duplicated
        // beats (e.g. overlapping live sources) — refuse the number rather than publish it.
        if HRVAnalyzer.spotCaptureOverCounted(beatTimeMs: raw.reduce(0, +),
                                              captureMs: Double(captureMs)) {
            result = HRVAnalyzer.HRVResult(rmssd: nil, sdnn: nil, meanNN: nil, pnn50: nil,
                                           nInput: raw.count, nClean: 0)
            overCounted = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) { phase = .done }
            return
        }
        // HRV & Autonomic test mode (Group G): when the mode is on, emit the cleaning trace (nInput /
        // nClean / rejected fraction, the range + Malik ectopic counts, the minBeats + spot gates,
        // RMSSD/SDNN/meanNN) tagged `.hrv`. analyzeTrace returns the SAME HRVResult `analyze` would
        // (it reuses analyze verbatim), so the headline RMSSD is byte-identical with the trace on or off.
        // Zero cost when off: the gate is one UserDefaults bool read and analyzeTrace is never called, so
        // the plain `analyze` path below runs untouched.
        if TestCentre.active(.hrv) {
            let (traced, lines) = HRVAnalyzer.analyzeTrace(
                rawRR: raw, maxRejectedFraction: HRVAnalyzer.defaultSpotMaxRejectedFraction, path: "spot")
            for line in lines { live.append(log: line, domain: .hrv) }
            result = traced
        } else {
            result = HRVAnalyzer.analyze(rawRR: raw,
                                         maxRejectedFraction: HRVAnalyzer.defaultSpotMaxRejectedFraction)
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) { phase = .done }
    }

    // MARK: - Live R-R ingest (mirrors BreathingView)

    /// Append newly-arrived R-R intervals to the capture buffer (only while capturing) and refresh the
    /// running RMSSD indicator. The published `rr` is the latest set of intervals.
    private func ingest(_ rr: [Int]) {
        guard phase == .capturing, !rr.isEmpty,
              let ms = captureElapsedMs(), Self.captureWindowOpen(elapsedMs: ms) else { return }
        captureBuffer.append(contentsOf: rr)
        captureArrivals.append(contentsOf: rr.map { _ in Double(ms) / 1000 })
        runningRMSSD = HRVAnalyzer.rmssdRaw(captureBuffer.map(Double.init))
    }

    // MARK: - Save

    /// Persist the snapshot's RMSSD as a single metric point (key "hrv_snapshot", source "manual-hrv",
    /// today's day). Idempotent on (deviceId, day, key) — a second reading the same day overwrites the
    /// earlier one, matching every other importer's upsert semantics.
    private func save(_ result: HRVAnalyzer.HRVResult) {
        guard let rmssd = result.rmssd else { return }
        let day = Repository.dayString(Date())
        let point = MetricPoint(day: day, key: HRVSnapshot.metricKey, value: rmssd)
        saved = true                    // optimistic — the write is local + idempotent
        Task {
            guard let store = await model.repo.storeHandle() else {
                saved = false
                return
            }
            do {
                try await store.upsertMetricSeries([point], deviceId: HRVSnapshot.sourceId)
                await model.repo.refresh()
            } catch {
                saved = false
            }
        }
    }

    // MARK: - Pure formatting helpers (shared with the tests)

    static func format(_ value: Double?, _ fmt: String) -> String {
        guard let value else { return "—" }
        return String(format: fmt, value)
    }

    /// Mean heart rate (bpm) from the mean NN interval (ms): 60000 / meanNN. nil when meanNN is missing
    /// or non-positive.
    static func meanHR(meanNN: Double?) -> Double? {
        guard let meanNN, meanNN > 0 else { return nil }
        return 60_000.0 / meanNN
    }

    /// Whole seconds left for a monotonic elapsed time, never negative.
    static func remainingSeconds(elapsedMs: Int) -> Int {
        max(0, captureSeconds - elapsedMs / 1000)
    }

    /// The ingest gate: intervals on or after the 60-second deadline stay out, however late the
    /// countdown timer fires.
    static func captureWindowOpen(elapsedMs: Int) -> Bool {
        elapsedMs < captureSeconds * 1000
    }
}

/// Snapshot-write constants — the metric-series key + source id the manual HRV reading banks under.
/// Kept as a tiny namespace so the source id ("manual-hrv") and key ("hrv_snapshot") are
/// single-sourced.
enum HRVSnapshot {
    /// Generic metric-series key for a manual HRV reading.
    static let metricKey = "hrv_snapshot"
    /// Source id this manual reading is stored under — its own source so it sits beside WHOOP / Apple
    /// for the per-source explorer, exactly like the other manual/imported sources.
    static let sourceId = "manual-hrv"
}
