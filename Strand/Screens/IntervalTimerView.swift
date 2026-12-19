import SwiftUI
import Foundation
import StrandDesign

/// Silent haptic HIIT interval timer.
///
/// Train hands-free: the strap buzzes every transition so you never have to look
/// at the screen. Strong triple-buzz at the start of each WORK block, a short
/// single buzz into REST, a 3-2-1 tick on the last seconds of every phase, and a
/// long 5-loop buzz when the whole session finishes. With no strap bonded it still
/// works as a big glanceable visual timer (just without haptics).
struct IntervalTimerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    // MARK: Config (persisted only in-view)

    @State private var workSeconds: Int = 30
    @State private var restSeconds: Int = 15
    @State private var rounds: Int = 8

    // MARK: Run state

    private enum Phase { case work, rest, done
        var label: String {
            switch self {
            case .work: return String(localized: "WORK")
            case .rest: return String(localized: "REST")
            case .done: return String(localized: "DONE")
            }
        }
    }

    @State private var phase: Phase = .work
    @State private var currentRound: Int = 1
    @State private var remaining: Int = 30          // seconds left in the current phase
    @State private var running: Bool = false
    @State private var elapsed: Int = 0             // total elapsed seconds across the session

    // MARK: iPhone haptics (iOS only)
    //
    // The strap buzz (`buzz`) only fires when a strap is bonded; on iPhone the device in
    // the user's hand has a Taptic Engine, so we mirror every transition cue with native
    // haptics that fire regardless of bond state. A monotonically-bumped Int token drives a
    // single `.sensoryFeedback`, so even a repeated cue (the 3-2-1 tick three seconds running)
    // re-fires because the trigger value always changes.
    #if os(iOS)
    private enum HapticCue { case work, rest, tick, done }
    @State private var lastHaptic: HapticCue = .work
    @State private var hapticTick: Int = 0
    #endif

    // 1Hz tick.
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    // MARK: Derived

    private var phaseDuration: Int {
        switch phase {
        case .work: return max(1, workSeconds)
        case .rest: return max(1, restSeconds)
        case .done: return 1
        }
    }

    /// 0...1 progress through the current interval.
    private var intervalProgress: Double {
        guard phaseDuration > 0 else { return 0 }
        let done = Double(phaseDuration - remaining)
        return min(1, max(0, done / Double(phaseDuration)))
    }

    /// Total planned session length in seconds (work*rounds + rest*(rounds-1)).
    private var totalPlanned: Int {
        guard rounds > 0 else { return 0 }
        return workSeconds * rounds + restSeconds * max(0, rounds - 1)
    }

    /// The active phase's OKLCH ramp and accent colour: WORK uses Effort, REST uses Rest,
    /// DONE uses Recovery.
    private var phaseRamp: ScoreRamp {
        switch phase {
        case .work: return .effort
        case .rest: return .rest
        case .done: return .recovery
        }
    }

    private var phaseColor: Color {
        switch phase {
        case .work: return StrandPalette.effortColor
        case .rest: return StrandPalette.restColor
        case .done: return StrandPalette.statusPositive
        }
    }

    private var isFinished: Bool { phase == .done }

    private struct Preset: Identifiable {
        let id: String
        let work: Int
        let rest: Int
        let rounds: Int
        var label: String { "\(work)/\(rest)" }
    }

    private static let presets: [Preset] = [
        Preset(id: "20-10", work: 20, rest: 10, rounds: 8),
        Preset(id: "30-15", work: 30, rest: 15, rounds: 8),
        Preset(id: "40-20", work: 40, rest: 20, rounds: 8),
        Preset(id: "45-15", work: 45, rest: 15, rounds: 10),
    ]

    // MARK: Body

    var body: some View {
        ScreenScaffold(title: "Interval Timer",
                       topBackground: liquidScaffoldSky(height: 560),
                       topBackgroundScrollHeight: 560) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                stageCard
                configCard
            }
        }
        .onReceive(ticker) { _ in tick() }
        .onChangeCompat(of: workSeconds) { _ in if !running { resetToStart() } }
        .onChangeCompat(of: restSeconds) { _ in if !running { resetToStart() } }
        .onChangeCompat(of: rounds) { _ in
            if currentRound > rounds { currentRound = rounds }
            if !running { resetToStart() }
        }
        .onAppear { if remaining == 0 { resetToStart() } }
        // Keep the screen awake while a session runs (no-op on macOS). One onChange covers
        // every running→false transition — manual pause, auto-finish, and reset — and the
        // onDisappear is a safety net so navigating away mid-run never leaves the idle timer
        // disabled app-wide.
        .onChangeCompat(of: running) { ScreenIdle.keepAwake($0) }
        .onDisappear { ScreenIdle.keepAwake(false) }
        #if os(iOS)
        // iPhone haptics: one modifier emits a different feel per cue, re-firing on every
        // token bump. Fires regardless of strap bond so the timer is fully usable unstrapped.
        .sensoryFeedback(trigger: hapticTick) { _, _ in
            switch lastHaptic {
            case .work: return .impact(weight: .heavy)      // strong cue into WORK
            case .rest: return .impact(weight: .light)      // soft cue into REST
            case .tick: return .selection                   // 3-2-1 countdown tick
            case .done: return .success                     // session complete
            }
        }
        #endif
    }

    // MARK: Stage card — the countdown hero + integrated session progress

    private var stageCard: some View {
        NoopCard(padding: 20) {
            VStack(spacing: 18) {
                HStack(alignment: .center) {
                    phaseChip
                    Spacer()
                    roundChip
                }

                heroRing
                    .frame(maxWidth: .infinity)
                    .animation(.snappy, value: remaining)

                controls

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Session")
                            .font(StrandFont.footnote.weight(.medium))
                            .foregroundStyle(StrandPalette.textSecondary)
                        Spacer()
                        Text("\(timeString(elapsed)) / \(timeString(totalPlanned))")
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.textPrimary)
                    }

                    PipBar(value: sessionProgress, range: 0...1, segments: 24,
                           tint: phaseColor, height: 8)
                        .accessibilityLabel("Session progress")
                        .accessibilityValue("\(Int((sessionProgress * 100).rounded())) percent")

                    HStack(spacing: 8) {
                        overviewStat(String(localized: "Work"), "\(workSeconds)s", StrandPalette.effortColor)
                        overviewStat(String(localized: "Rest"), "\(restSeconds)s", StrandPalette.restColor)
                        overviewStat(String(localized: "Rounds"), "\(rounds)", StrandPalette.textPrimary)
                        overviewStat(String(localized: "Remaining"), timeString(max(0, totalPlanned - elapsed)), StrandPalette.textSecondary)
                    }
                }
                .padding(.top, 2)

                HStack(spacing: 6) {
                    Circle()
                        .fill(live.bonded ? StrandPalette.statusPositive : StrandPalette.textTertiary)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(live.bonded ? "Buzz cues on" : "Connect strap for buzz cues")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    /// Bevel-style phase-progress ring with OKLCH ramp gradient, subtle groove, and tabular countdown.
    private var heroRing: some View {
        let diameter: CGFloat = 232
        let lineWidth: CGFloat = 16
        let fraction = isFinished ? 1 : intervalProgress
        let arcGradient = AngularGradient(
            gradient: phaseRamp.gradient,
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(max(12, 360 * fraction))
        )
        return ZStack {
            Circle()
                .fill(NoopVisualStyle.inset.opacity(0.45))
                .padding(lineWidth * 0.5)
            Circle()
                .stroke(NoopVisualStyle.inset,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            if fraction > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(fraction, 0), 1)))
                    .stroke(arcGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.snappy, value: fraction)
            }
            VStack(spacing: 4) {
                Text(isFinished ? "✓" : "\(remaining)")
                    .font(GlowRing.centerFont(diameter: diameter))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                Text(isFinished ? "SESSION DONE" : "SECONDS")
                    .font(StrandFont.overline)
                    .tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .padding(.horizontal, lineWidth + 8)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isFinished ? "Session done" : "\(remaining) seconds remaining in \(phase.label)")
    }

    private var phaseChip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(phaseColor)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(phase.label)
                .font(StrandFont.footnote.weight(.bold))
                .tracking(1.4)
                .foregroundStyle(phaseColor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(phaseColor.opacity(0.14), in: Capsule(style: .continuous))
    }

    private var roundChip: some View {
        HStack(spacing: 5) {
            Text("ROUND").strandOverline()
            Text("\(min(currentRound, rounds))")
                .font(StrandFont.number(17))
                .foregroundStyle(StrandPalette.textPrimary)
            Text("/ \(rounds)")
                .font(StrandFont.number(17))
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(NoopVisualStyle.inset, in: Capsule(style: .continuous))
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NoopMetrics.space3) {
                startButton(fullWidth: true)
                resetButton(fullWidth: false).fixedSize(horizontal: true, vertical: false)
            }
            VStack(spacing: NoopMetrics.rowSpacing) {
                startButton(fullWidth: true)
                resetButton(fullWidth: true)
            }
        }
    }

    private func startButton(fullWidth: Bool) -> some View {
        NoopButton(running ? "Pause" : (isFinished ? "Restart" : "Start"),
                   systemImage: running ? "pause.fill" : "play.fill",
                   kind: .primary, fullWidth: fullWidth) {
            if isFinished { resetToStart() }
            toggleRunning()
        }
    }

    private func resetButton(fullWidth: Bool) -> some View {
        NoopButton("Reset", systemImage: "arrow.uturn.backward",
                   kind: .secondary, fullWidth: fullWidth) {
            stopAndReset()
        }
        .disabled(!running && remaining == phaseDuration && currentRound == 1 && phase == .work && elapsed == 0)
    }

    private var sessionProgress: Double {
        guard totalPlanned > 0 else { return 0 }
        return min(1, max(0, Double(elapsed) / Double(totalPlanned)))
    }

    private func overviewStat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(StrandFont.number(17))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Config card

    private var configCard: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Text("Configure")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(.horizontal, 4)

            NoopCard(padding: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets) { preset in
                            let selected = workSeconds == preset.work && restSeconds == preset.rest && rounds == preset.rounds
                            Button {
                                workSeconds = preset.work
                                restSeconds = preset.rest
                                rounds = preset.rounds
                            } label: {
                                Text(verbatim: preset.label)
                                    .font(StrandFont.captionNumber.weight(.semibold))
                                    .foregroundStyle(selected ? StrandPalette.onAccent : StrandPalette.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(selected ? StrandPalette.accent : NoopVisualStyle.inset,
                                                in: Capsule(style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, NoopMetrics.cardPadding)
                    .padding(.vertical, 12)

                    Divider().overlay(StrandPalette.hairline).padding(.leading, NoopMetrics.cardPadding)
                    configStepper(title: String(localized: "Work"), unit: String(localized: "sec"), value: $workSeconds,
                                  range: 5...600, step: 5, tint: StrandPalette.effortColor)
                    Divider().overlay(StrandPalette.hairline).padding(.leading, NoopMetrics.cardPadding)
                    configStepper(title: String(localized: "Rest"), unit: String(localized: "sec"), value: $restSeconds,
                                  range: 5...600, step: 5, tint: StrandPalette.restColor)
                    Divider().overlay(StrandPalette.hairline).padding(.leading, NoopMetrics.cardPadding)
                    configStepper(title: String(localized: "Rounds"), unit: nil, value: $rounds,
                                  range: 1...30, step: 1, tint: StrandPalette.textPrimary)
                }
                .disabled(running)
                .opacity(running ? StrandPalette.disabledOpacity : 1)
            }
        }
    }

    private func configStepper(title: String, unit: String?, value: Binding<Int>,
                               range: ClosedRange<Int>, step: Int, tint: Color) -> some View {
        HStack {
            Text(title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(value.wrappedValue)")
                    .font(StrandFont.number(20))
                    .foregroundStyle(tint)
                    .frame(minWidth: 40, alignment: .trailing)
                if let unit {
                    Text(unit).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                }
            }
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
                .accessibilityLabel("\(title) \(unit ?? "")")
        }
        .padding(.horizontal, NoopMetrics.cardPadding)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
    }

    // MARK: Timer logic

    private func tick() {
        guard running, !isFinished else { return }

        // Optional 3-2-1 countdown tick on the last seconds of the current phase.
        if remaining <= 3 && remaining >= 1 {
            buzz(loops: 1)
            #if os(iOS)
            haptic(.tick)
            #endif
        }

        if remaining > 1 {
            remaining -= 1
            elapsed += 1
            return
        }

        // remaining hits 0 — advance to the next phase/round.
        elapsed += 1
        advancePhase()
    }

    private func advancePhase() {
        switch phase {
        case .work:
            if currentRound >= rounds {
                // Last work block finished → session complete.
                finishSession()
            } else {
                // Into rest.
                phase = .rest
                remaining = max(1, restSeconds)
                buzz(loops: 1)              // short cue into rest
                #if os(iOS)
                haptic(.rest)
                #endif
            }
        case .rest:
            // Rest done → next round's work.
            currentRound += 1
            phase = .work
            remaining = max(1, workSeconds)
            buzz(loops: 3)                  // strong cue into work
            #if os(iOS)
            haptic(.work)
            #endif
        case .done:
            break
        }
    }

    private func finishSession() {
        withAnimation(.snappy) {
            phase = .done
            remaining = 0
            running = false
        }
        buzz(loops: 5)                      // long completion cue
        #if os(iOS)
        haptic(.done)
        #endif
    }

    private func toggleRunning() {
        if isFinished { return }
        if running {
            running = false
        } else {
            // Starting fresh from a clean reset → fire the opening WORK cue.
            let startingFresh = (phase == .work && currentRound == 1
                                 && remaining == max(1, workSeconds) && elapsed == 0)
            running = true
            if startingFresh {
                buzz(loops: 3)
                #if os(iOS)
                haptic(.work)
                #endif
            }
        }
    }

    private func stopAndReset() {
        running = false
        resetToStart()
    }

    /// Reset run state back to round 1 / start of work, using current config.
    private func resetToStart() {
        phase = .work
        currentRound = 1
        remaining = max(1, workSeconds)
        elapsed = 0
    }

    /// Fire a strap buzz (no-op when not bonded — `buzz` already guards, but we
    /// also skip the call entirely so this stays a pure visual tool when unbonded).
    private func buzz(loops: UInt8) {
        guard live.bonded else { return }
        model.buzz(loops: loops, gate: HapticPrefs.intervals)
    }

    #if os(iOS)
    /// Fire an iPhone haptic cue. Additive to `buzz` and unguarded by bond state, so the
    /// timer gives tactile feedback even with no strap. Bumping the token re-triggers
    /// `.sensoryFeedback` even when the same cue repeats.
    private func haptic(_ cue: HapticCue) {
        lastHaptic = cue
        hapticTick &+= 1
    }
    #endif

    // MARK: Formatting

    private func timeString(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let m = s / 60
        let r = s % 60
        return String(format: "%d:%02d", m, r)
    }
}

#if DEBUG
#Preview("Interval Timer") {
    IntervalTimerView()
        .environmentObject(AppModel())
        .environmentObject(LiveState())
        .frame(width: 720, height: 900)
        .preferredColorScheme(.dark)
}
#endif
