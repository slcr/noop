import SwiftUI
#if os(macOS)
import AppKit
#endif
import StrandDesign
import StrandAnalytics
import WhoopProtocol
import WhoopStore
import OuraProtocol

/// Live — the connected strap in real time, in the liquid finish. Built on the shared design system
/// (ScreenScaffold chrome + day-of-sky backdrop, StrandPalette, StrandFont) and the liquid vocabulary
/// (MetricRing for the live BPM gauge, LiquidThread for the live HR trace, LiquidTube for the effort
/// bars, frosted `card {}` surfaces, LiquidPressStyle on tappable rows) so it lines up with the Today
/// screen instead of the old flat-card layout.
///
/// LiveState (which publishes at ~1 Hz while a strap streams) is observed ONLY in leaf views
/// (`LiveHeartReadout`, `LivePhysiology`, `LiveHeaderStats`, `LiveSignalTrustRail`, `ActiveWorkoutLive`,
/// `LiveLogCard`, …) — the Today pattern — so a fresh HR / R-R / frame notify re-renders just that leaf,
/// never the whole screen. The parent only observes the coarse connection transitions it needs to re-arm
/// the stream and gate the layout.
struct LiveView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    /// Cross-screen navigation — drives the "Manage devices" affordance to the first-class Devices
    /// manager (where bands are paired / switched). The shell (sidebar on macOS, a sheet on iOS) routes
    /// the request; LiveView never needs to know which.
    @EnvironmentObject private var router: NavRouter

    /// Which strap the user is pairing — persists across launches. Drives which
    /// BLE service we scan for so a WHOOP 4.0 scan never hangs on a WHOOP 5 wrist.
    @AppStorage("selectedWhoopModel") private var selectedModelRaw = WhoopModel.whoop4.rawValue
    private var selectedModel: WhoopModel { WhoopModel(rawValue: selectedModelRaw) ?? .whoop4 }

    /// "Card transparency" (0–100, default 100): fades the live console cards in lockstep with the frosted
    /// cards; content stays readable.
    @AppStorage(CardAppearancePrefs.opacityKey) private var cardOpacityPercent = CardAppearancePrefs.defaultPercent
    private var cardOpacity: Double { max(0, min(1, Double(cardOpacityPercent) / 100)) }

    /// Maps the picked strap model to the HRV-reading source so the spot caveat is honest (#537): a
    /// WHOOP 5/MG's R-R is optical PPG (noisier), a WHOOP 4 is electrical R-R.
    private var hrvSnapshotSource: SpotHrvReading.Source {
        switch selectedModel {
        case .whoop5mg: return .opticalPPG
        case .whoop4:   return .chestStrap
        }
    }

    /// Effort display scale (#268) — routes the live + saved workout Effort read-outs. Display-only.
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }

    /// Whether the ACTIVE registry device is a WHOOP, resolved once and handed to the leaves.
    private var activeIsWhoop: Bool {
        LiveConsoleReadout.activeIsWhoop(
            devices: model.deviceRegistry?.devices ?? [],
            activeId: model.deviceRegistry?.activeDeviceId,
        )
    }

    /// Whether the ACTIVE registry device is an Oura ring (#2305) — the ring-only affordances below.
    private var activeIsOura: Bool {
        LiveConsoleReadout.activeIsOura(
            devices: model.deviceRegistry?.devices ?? [],
            activeId: model.deviceRegistry?.activeDeviceId,
        )
    }

    /// The live ring's link phase, mirrored off the Oura source (#2305). Meaningful only under
    /// `activeIsOura`; `.disconnected` otherwise.
    private var ringPhase: OuraLiveSource.LinkPhase { model.ouraLinkPhase }

    /// A trusted WHOOP link, for the console readouts and the bond-only controls.
    ///
    /// Gated on the active device actually BEING a WHOOP (#2075). `LiveState` is one object that every
    /// live source writes into, so `connected && bonded` stays true for a bonded strap while an Oura
    /// ring is the device on screen. That showed the WHOOP pill, the WHOOP charge and live WHOOP-only
    /// controls under the ring's name, and made the pill's own ring branch unreachable, because this one
    /// is tested first.
    private var activeConnection: Bool { activeIsWhoop && live.connected && live.bonded }

    /// Single source for the pill and the offline Connect callout, so they cannot contradict.
    /// Same resolver as `LiveState.connectionStatus`, but with this view's registry-derived `activeIsWhoop`
    /// (#2075), which can lead the published `live.activeIsWhoop` for a frame on a device switch.
    /// One gate for the offline Connect callout and the controls row that defers to it (fix 5).
    private var offlineCalloutShown: Bool { activeIsWhoop && connectionStatus.offersConnect }

    private var connectionStatus: ConnectionStatus {
        .resolve(activeIsWhoop: activeIsWhoop, connected: live.connected, bonded: live.bonded,
                 encryptedBond: live.encryptedBond, streamingLiveHR: live.streamingLiveHR)
    }

    /// The display name of the active device from the registry ("WHOOP", a strap's nickname, …) — what
    /// the user is connected to, or would connect to. Falls back to "WHOOP" before the registry opens or
    /// when none is resolvable, keeping the WHOOP-first tone. Drives the active-device readout + copy.
    private var activeDeviceName: String {
        guard let registry = model.deviceRegistry,
              let active = registry.devices.first(where: { $0.id == registry.activeDeviceId })
        else { return "WHOOP" }
        return active.displayName
    }

    /// Live workout mode (#238) — presents the full in-exercise screen while a manual workout is
    /// active. Auto-opens when a workout begins; closing just hides it (the workout keeps recording).
    @State private var showLiveWorkout = false
    @State private var showStartSport = false
    @State private var confirmingEndWorkout = false

    /// Manual HRV snapshot (#127) — presents the "Take an HRV reading" screen as a sheet. Entry sits in
    /// the Session console and is only enabled while bonded (the reading needs the live R-R stream).
    @State private var showHRVSnapshot = false

    var body: some View {
        ScreenScaffold(title: "Live",
                       topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                consoleHeader
                // Can't-connect-at-all guidance: the strap wiped its bond (firmware update / WHOOP app
                // re-bond), so connects loop on "Peer removed pairing information". Show the re-pair steps
                // right here instead of silently retrying. (5/MG firmware reset, 2026-06)
                if let guide = live.reconnectGuide { reconnectGuideBanner(guide) }
                // Bond-refused guidance, shown right here on Live where people actually connect (it
                // also appears in Settings). A 5/MG strap still bonded to the WHOOP app refuses pairing
                // with "Encryption is insufficient" — this tells the user to free it and re-pair.
                if let hint = live.pairingHint { pairingHintBanner(hint) }
                // Primary Connect affordance, surfaced ABOVE the fold whenever there's no link, so an
                // offline user is not left with inert copy up top. It disappears the instant the radio
                // connects, and the strap list below carries Re-scan from then on.
                // WHOOP only (#2305): under a ring this card named the ring over a button that ran a
                // WHOOP scan — the #2303 reporter's Re-scan ran a full 5/MG handshake with the ring active.
                if offlineCalloutShown { offlineConnectCallout }
                // The ring's own above-the-fold affordance: its link phase and a reconnect, shown until
                // `auth OK` — the same "no link yet" slot the WHOOP callout fills.
                if activeIsOura, ringPhase != .authenticated { ringConnectCallout }
                bodyConsole
                // Low-bandwidth fallback note (#80): the radio couldn't sustain the WHOOP 4 R10/R11 raw
                // realtime burst, so live HR is riding the standard BLE Heart-Rate profile instead. Live HR
                // still works — this is informational, not an error — so it sits right under the readout in
                // a calm accent treatment rather than the amber warning banners above.
                if Self.shouldShowStandardHRNote(live.standardHRMode) {
                    standardHRNote(live.standardHRMode ?? "")
                }
                sessionConsole
                strapSection
                diagnosticsSection
            }
        }
        .onAppear { refreshLiveSession(); consumeActiveWorkoutRequest() }
        .onDisappear { model.stopRealtimeHR() }
        // A fresh bond/connection re-arms the BLE stream (Apple must re-send startRealtime on a new
        // connection) WITHOUT bumping the ref-count — `refreshLiveSession`'s `startRealtimeHR` already
        // counted this screen once on `.onAppear`, balanced by the single `stopRealtimeHR` above.
        // Re-counting here (multiple bonded/connected events per appearance, one disappear) would leave
        // the stream stuck armed after leaving Live (#681 ref-count balance).
        .onChangeCompat(of: live.bonded) { _ in reconnectLiveSession() }
        .onChangeCompat(of: live.connected) { _ in reconnectLiveSession() }
        // Live workout mode (#238): open the in-exercise screen the moment a workout starts.
        .onChangeCompat(of: model.activeWorkout != nil) { active in if active { showLiveWorkout = true } }
        .sheet(isPresented: $showLiveWorkout) {
            LiveWorkoutView(onClose: { showLiveWorkout = false })
                .environmentObject(model)
                .environmentObject(live)
        }
        // Pick a named sport before starting (#519) — the live workout view then opens
        // off the activeWorkout change above, so no extra navigation is needed here.
        .workoutSelectionCover(isPresented: $showStartSport) {
            StartWorkoutSheet { name in model.startWorkout(sport: name) }
        }
        // Manual HRV snapshot (#127) — a still, seated 60s R-R reading.
        .sheet(isPresented: $showHRVSnapshot) {
            // Tell the reading where its R-R is coming from so the caveat is honest (#537): a WHOOP 5/MG
            // derives R-R from the optical pulse signal (noisier) while a WHOOP 4 / chest strap is
            // electrical R-R. Driven off the picked strap model.
            HRVSnapshotView(onClose: { showHRVSnapshot = false }, source: hrvSnapshotSource)
                .environmentObject(model)
                .environmentObject(live)
        }
        .alert("End this workout?", isPresented: $confirmingEndWorkout) {
            Button("Cancel", role: .cancel) { }
            Button("End workout", role: .destructive) {
                model.endWorkout()
            }
        } message: {
            Text("This stops recording and saves what's captured so far. It can't be resumed.")
        }
    }

    // MARK: - Frosted card helper (matches LiquidTodayView.card: rounded 22 + resting hairline)

    private func card<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoopPanelSurface(cornerRadius: 22, surfaceOpacity: cardOpacity))
    }

    // MARK: - Console header

    /// The console's top card: the active device and its connection state, then battery / worn / synced.
    /// The connection line is `connectionStatus.label`, the one status every surface reads, so there is
    /// no second badge restating it. The high-frequency stats live in the `LiveHeaderStats` leaf so their
    /// notifies don't re-render the whole screen.
    private var consoleHeader: some View {
        card {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(spacing: NoopMetrics.space3) {
                    IconTile(symbol: "applewatch.side.right", tint: statusColor)
                    VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                        Text(activeDeviceName)
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        // Distinguishes a GENUINE encrypted bond from the 5/MG live-HR shortcut that flips
                        // `bonded` over the unbonded standard profile (#69): "Bonded · streaming" only with
                        // encryptedBond, "Live HR (not fully paired)" otherwise.
                        HStack(spacing: 6) {
                            Circle().fill(statusColor).frame(width: 7, height: 7)
                                .accessibilityHidden(true)
                            Text(connectionStatus.label)
                                .font(StrandFont.footnote)
                                .foregroundStyle(StrandPalette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: NoopMetrics.space2)
                    if live.backfilling {
                        SourceBadge("SYNCING \(live.syncChunksThisSession)", tint: StrandPalette.metricCyan)
                    }
                }
                .accessibilityElement(children: .combine)
                Divider().overlay(StrandPalette.hairline)
                LiveHeaderStats(activeConnection: activeConnection, activeIsWhoop: activeIsWhoop)
            }
        }
    }

    private var statusColor: Color {
        switch connectionStatus {
        case .bondedStreaming, .ringStreaming: StrandPalette.accent
        case .liveNotPaired, .connected, .pairedIdle: StrandPalette.statusWarning
        case .disconnected: StrandPalette.metricRose
        }
    }

    /// A plain section title, the same treatment as the Settings groups.
    private func groupTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(StrandFont.headline)
            .foregroundStyle(StrandPalette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    /// A card of full-width rows, edge to edge, on the same frosted surface as `card {}`.
    private func rowCard<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Clip the rows (their press highlight), not the surface, which keeps its shadow.
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(NoopPanelSurface(cornerRadius: 22, surfaceOpacity: cardOpacity))
    }

    // MARK: - Body console (live BPM ring + live physiology)

    /// The console's centrepiece: a live BPM ring beside a live-physiology stack (R-R tube,
    /// rolling RMSSD, last frame/event). Side-by-side on a wide window (Mac), stacked on a narrow one
    /// (iPhone) via ViewThatFits. Both halves are leaf views that own LiveState so the 1 Hz HR / R-R
    /// notifies re-render only them, not the whole console. The card carries the Effort tint world.
    private var bodyConsole: some View {
        card {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: NoopMetrics.space6) {
                    LiveHeartReadout(activeIsWhoop: activeIsWhoop, activeIsOura: activeIsOura, hrMax: model.profile.hrMax)
                        .frame(minWidth: 260, maxWidth: 340)
                    Divider().overlay(StrandPalette.hairline)
                    LivePhysiology(activeIsWhoop: activeIsWhoop)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: NoopMetrics.space5) {
                    LiveHeartReadout(activeIsWhoop: activeIsWhoop, activeIsOura: activeIsOura, hrMax: model.profile.hrMax)
                    Divider().overlay(StrandPalette.hairline)
                    LivePhysiology(activeIsWhoop: activeIsWhoop)
                }
            }
        }
    }

    // MARK: - Session console (record / inspect the current stream)

    @ViewBuilder private var sessionConsole: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            groupTitle("Session")
            if let w = model.activeWorkout {
                activeWorkoutCard(w)
            } else {
                card {
                    VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                        Text(activeConnection
                             ? "Record a workout from the live stream, or take a 60-second HRV reading while sitting still."
                             : "Connect the strap to record a workout or take an HRV reading.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        // Side by side when both labels fit, stacked otherwise, so neither truncates.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: NoopMetrics.rowSpacing) { sessionActions }
                            VStack(spacing: NoopMetrics.rowSpacing) { sessionActions }
                        }
                    }
                }
                if let last = model.lastWorkout {
                    workoutSavedRow(last)
                }
            }
        }
    }

    @ViewBuilder private var sessionActions: some View {
        NoopButton("Start workout", systemImage: "figure.run", kind: .primary, fullWidth: true) {
            showStartSport = true
        }
        .disabled(!activeConnection)
        .help("Track a workout manually. Records heart rate and effort until you end it.")

        // Manual HRV snapshot (#127) — a still, seated 60s R-R reading. Needs the live R-R
        // stream, so it's gated on a bonded connection just like the workout action.
        NoopButton("HRV reading", systemImage: "waveform.path.ecg", kind: .secondary, fullWidth: true) {
            showHRVSnapshot = true
        }
        .disabled(!activeConnection)
        .help(activeConnection
              ? "Take a 60-second seated HRV reading from the live R-R stream."
              : "Connect your strap first. The reading needs the live R-R stream.")
    }

    private func activeWorkoutCard(_ w: AppModel.ActiveWorkout) -> some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle().fill(StrandPalette.metricRose).frame(width: 8, height: 8)
                    // "RECORDING" is a factual claim, and while paused nothing IS being recorded — the
                    // sample capture drops every reading. So the label swaps rather than gaining a tag
                    // beside it, which would leave the card asserting both at once. Reuses the "Paused"
                    // string #1533 already localized. (The Today card says "IN PROGRESS", which stays
                    // true while paused, so it keeps its label and takes the tag instead.)
                    Text(w.isPaused ? "Paused" : "RECORDING WORKOUT").font(StrandFont.overline)
                        .tracking(StrandFont.overlineTracking)
                        .foregroundStyle(w.isPaused ? StrandPalette.textSecondary : StrandPalette.metricRose)
                    Spacer()
                    // Re-render once a second so the elapsed clock ticks without a manual Timer.
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(ActiveWorkoutClock.clock(Int(w.elapsed(at: context.date))))
                            .font(StrandFont.number(17)).monospacedDigit()
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                }
                // Live HR / avg / peak / effort — the leaf owns LiveState + the active workout so the
                // 1 Hz stat refresh re-renders only these tiles, plus a liquid effort tube under them.
                ActiveWorkoutLive(workout: w, effortScale: effortScale)
                // The card used to offer End and nothing else, so the only IRREVERSIBLE control was the
                // one reachable without opening the live view, while Pause — the reversible one — was
                // not. Pause/Resume is one toggle (a paused session has exactly one sensible action), and
                // End moves to its own row so a destructive tap is not adjacent to a routine one.
                HStack(spacing: NoopMetrics.rowSpacing) {
                    NoopButton(w.isPaused ? "Resume" : "Pause",
                               systemImage: w.isPaused ? "play.fill" : "pause.fill",
                               kind: .secondary, fullWidth: true) {
                        model.toggleWorkoutPause()
                    }
                    // Re-open the full live workout screen (#238) after it's been dismissed.
                    NoopButton("Open live view", systemImage: "rectangle.expand.vertical",
                               kind: .secondary, fullWidth: true) {
                        showLiveWorkout = true
                    }
                }
                NoopButton("End workout", systemImage: "stop.circle.fill",
                           kind: .destructive, fullWidth: true) {
                    confirmingEndWorkout = true
                }
            }
        }
    }

    private func workoutSavedRow(_ row: WorkoutRow) -> some View {
        let mins = Int((row.durationS ?? 0) / 60)
        let parts = [String(localized: "\(mins) min"), row.avgHr.map { String(localized: "\($0) avg bpm") },
                     row.strain.map { String(localized: "effort \(UnitFormatter.effortDisplay($0, scale: effortScale))") }].compactMap { $0 }
        return HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(StrandPalette.accent)
            Text("Workout saved · \(parts.joined(separator: " · "))")
                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    private func reconnectGuideBanner(_ guide: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(icon: "exclamationmark.triangle.fill")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Can't connect: your strap's pairing was reset")
                    .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                Text(guide)
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(NoopMetrics.space3)
        .background(NoopPanelSurface(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(StrandPalette.statusWarning.opacity(0.5), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reconnect help: \(guide)")
    }

    private func pairingHintBanner(_ hint: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(icon: "exclamationmark.triangle.fill")
                .foregroundStyle(StrandPalette.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Live HR works. Free the strap to unlock buzz, alarms & sync")
                    .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                Text(hint)
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(NoopMetrics.space3)
        .background(NoopPanelSurface(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(StrandPalette.statusWarning.opacity(0.5), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pairing help: \(hint)")
    }

    /// Whether the low-bandwidth standard-HR fallback note should render. The note explains that live HR
    /// is coming over the standard BLE Heart-Rate profile because the radio couldn't sustain the full
    /// stream (#80). Shown only when LiveState carries a non-empty note string; pure so it's unit-testable
    /// without standing up a SwiftUI view.
    static func shouldShowStandardHRNote(_ note: String?) -> Bool {
        guard let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return true
    }

    /// Calm inline note for the #80 low-bandwidth fallback. Unlike the amber pairing/reconnect banners this
    /// is NOT a warning — live HR is working — so it uses the accent (health-green) treatment with a signal
    /// glyph. Mirrors the banner layout (icon + headline + one-line explanation) for visual consistency.
    private func standardHRNote(_ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(icon: "antenna.radiowaves.left.and.right")
                .foregroundStyle(StrandPalette.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Standard HR mode (low bandwidth)")
                    .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                Text(detail)
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Other metrics (R-R, frames, battery, history) need a full sync.")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(NoopMetrics.space3)
        .background(NoopPanelSurface(tint: StrandPalette.accent, cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(StrandPalette.accent.opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Standard HR mode, low bandwidth. \(detail)")
    }

    // MARK: - Strap picker

    /// Pick the strap family to scan for. Switching the selection drops the current strap's bond so the
    /// newly-picked one connects fresh — letting a user move between a WHOOP 4 and a 5/MG.
    private var modelPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Strap").font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                SegmentedPillControl(
                    WhoopModel.allCases,
                    selection: Binding(
                        get: { selectedModel },
                        set: { newModel in
                            guard newModel.rawValue != selectedModelRaw else { return }
                            selectedModelRaw = newModel.rawValue
                            // Clear the previous strap's sticky bond/connection so the next scan targets the
                            // new family's service and bonds it fresh.
                            model.prepareStrapSwitch()
                        }
                    ),
                    label: { $0.displayName }
                )
                Spacer()
            }
            // Proactive 5/MG guidance: the strap bonds to one host at a time, so if it's still paired in
            // the official WHOOP app a scan here finds nothing. Shown the moment 5/MG is picked — not only
            // after a failed scan (#130) or a bond-refusal (which is the separate `pairingHint` banner).
            if selectedModel == .whoop5mg { whoop5PairingNote }
        }
    }

    private var whoop5PairingNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(icon: "info.circle").foregroundStyle(StrandPalette.accent)
            Text("WHOOP 5.0/MG pairs with one app at a time. If a scan finds nothing, unpair it in the official WHOOP app and fully close that app, then Scan again.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Offline connect callout

    /// The above-the-fold primary Connect affordance, shown only while the strap is offline, so the
    /// offline state has an obvious action up top. The strap list below drops its own Scan row meanwhile.
    @ViewBuilder private var offlineConnectCallout: some View {
        card {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(alignment: .top, spacing: NoopMetrics.space3) {
                    IconTile(symbol: "antenna.radiowaves.left.and.right")
                    VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                        Text("Start a live stream")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        // Name the band Scan will connect to, and point pairing/switching at Devices — so
                        // an offline user knows both what this button does and where to add a different band.
                        Text("Scan connects to \(activeDeviceName). To pair or switch bands, open Devices.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                scanButton
            }
        }
    }

    // MARK: - Strap controls

    /// The strap's actions as one list: connect, buzz, battery, devices, and Disconnect last so the
    /// destructive row never sits between routine ones.
    ///
    /// Scan / Buzz / Disconnect are the WHOOP path (`model.scan` → `BLEManager.connect`, the explicit
    /// user-connect that bypasses the #1881 active-device gate on purpose). A ring gets its own reconnect
    /// row; any other brand keeps the Devices row alone.
    private var strapSection: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            groupTitle(activeIsOura ? "Ring" : "Strap")
            // Show the strap picker whenever we're not actively streaming, so a user with both a
            // WHOOP 4 and a 5/MG can switch between them. (It used to hide once `bonded`, which is
            // sticky across disconnects — so after the first pairing the picker vanished for good.)
            // WHOOP only (#2305): `activeConnection` is false for a ring BY CONSTRUCTION, so without
            // the brand gate the WHOOP picker was shown MORE readily under a ring than under a strap.
            if activeIsWhoop, !activeConnection { card { modelPicker } }
            rowCard {
                if activeIsWhoop {
                    // Board UI fix 5: while the offline callout above the fold carries Scan & connect,
                    // this list drops its copy, so the screen has exactly one connect action.
                    if !offlineCalloutShown {
                        LiveRow(live.connected ? "Re-scan" : "Scan & connect",
                                icon: "antenna.radiowaves.left.and.right") {
                            model.scan(model: selectedModel)
                        }
                        LiveRowDivider()
                    }
                    LiveRow("Buzz strap", icon: "waveform.path") {
                        // #921: the confirmed one-shot sequence (pattern + RUN_ALARM, acked). A bare
                        // pattern write here was the same silent no-buzz path the Siri shortcut hit on a
                        // WHOOP 4.0.
                        model.buzzStrapOnce()
                    }
                    .disabled(!activeConnection)
                    .help("Fire a test haptic buzz on the strap (requires an active strap connection)")
                    LiveRowDivider()
                    LiveRow("Refresh battery", icon: "battery.75percent") {
                        model.getBattery()
                    }
                    .disabled(!activeConnection)
                    LiveRowDivider()
                } else if activeIsOura, ringPhase == .authenticated {
                    // Before `auth OK` the callout above carries the reconnect, so it is not offered twice.
                    // No Buzz (the ring has no haptic) and no Disconnect (a stopped ring source would not
                    // reconnect for the night; Devices is where a ring is deactivated).
                    LiveRow("Reconnect ring", icon: "arrow.clockwise") { model.reconnectOuraRing() }
                    LiveRowDivider()
                }
                // Where to pair / switch bands, one tap away in every connection state. The shell routes
                // it via `NavRouter`: macOS selects the Devices sidebar item, iOS presents Devices.
                LiveRow("Manage devices", icon: "badge.plus.radiowaves.right",
                        detail: String(localized: "Pair or switch bands."), showsChevron: true) {
                    router.openDevices()
                }
                .accessibilityHint("Opens the Devices screen, where you pair and switch bands.")
                if activeIsWhoop {
                    LiveRowDivider()
                    LiveRow("Disconnect", icon: "antenna.radiowaves.left.and.right.slash",
                            tint: StrandPalette.metricRose, titleTint: StrandPalette.metricRose) {
                        model.disconnect()
                    }
                    .disabled(!live.connected)
                }
            }
        }
    }

    // MARK: - Diagnostics

    /// Signal quality and the strap log, each on its own page so the console stays about the live
    /// readout. Users look on Live first when something's wrong (#507/#509), so both stay one tap away.
    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            groupTitle("Diagnostics")
            rowCard {
                NavigationLink {
                    LiveSignalQualityPage(activeIsWhoop: activeIsWhoop)
                } label: {
                    LiveRowLabel("Signal quality", icon: "lock.shield",
                                 detail: String(localized: "Whether each live reading is current."),
                                 showsChevron: true)
                }
                .buttonStyle(LiquidPressStyle())
                LiveRowDivider()
                NavigationLink {
                    LiveStrapLogPage()
                } label: {
                    LiveRowLabel("Strap log", icon: "list.bullet.rectangle",
                                 detail: String(localized: "Copy or save it for a bug report."),
                                 showsChevron: true)
                }
                .buttonStyle(LiquidPressStyle())
            }
        }
    }

    // MARK: - Ring controls (#2305)

    /// The ring's above-the-fold card while it is not yet authenticated: the honest phase line and the
    /// ring reconnect. Same slot and shape as `offlineConnectCallout`, which is WHOOP-only.
    @ViewBuilder private var ringConnectCallout: some View {
        card {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(alignment: .top, spacing: NoopMetrics.space3) {
                    IconTile(symbol: "antenna.radiowaves.left.and.right")
                    VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                        Text(LiveRingCopy.status(ringPhase, streaming: false))
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text("Reconnect drops the current link, if any, and connects to the ring again. To pair or switch bands, open Devices.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                // Enabled in every phase: a ring parked in `.authenticating` (#2303) is exactly the case
                // this exists for. `OuraLiveSource.reconnect()` through the coordinator, so it can only
                // reach the ring that is the live source.
                NoopButton("Reconnect ring", systemImage: "arrow.clockwise",
                           kind: .primary, fullWidth: true) {
                    model.reconnectOuraRing()
                }
            }
        }
    }

    private var scanButton: some View {
        NoopButton(live.connected ? "Re-scan" : "Scan & connect",
                   systemImage: "antenna.radiowaves.left.and.right",
                   kind: .primary, fullWidth: true) {
            model.scan(model: selectedModel)
        }
    }

    /// Live tab appeared: take a ref-count on the realtime stream (arms it on the 0→1 edge) and pull a
    /// battery reading. Balanced by the single `stopRealtimeHR()` on `.onDisappear`.
    private func refreshLiveSession() {
        guard activeConnection else { return }
        model.startRealtimeHR()
        model.getBattery()
    }

    /// Honour a one-shot "Return to workout" from the Today indicator card: present the in-exercise screen
    /// for an already-running workout, then clear the flag. The #238 "a workout just started" transition
    /// trigger never fires for a session that is already in flight, so this is the path that re-opens it.
    /// Guarded on a live `activeWorkout` so a stale flag can never present an empty live-workout sheet, and
    /// it sets the SAME `showLiveWorkout` one-shot the manual re-open button uses (no new sheet machinery).
    private func consumeActiveWorkoutRequest() {
        guard router.presentActiveWorkout else { return }
        router.presentActiveWorkout = false
        if model.activeWorkout != nil { showLiveWorkout = true }
    }

    /// A fresh bond/connection landed while the Live tab is up: re-arm the BLE stream (Apple re-sends
    /// startRealtime on a new connection) and refresh battery — WITHOUT taking another ref-count, since
    /// these events can fire several times per appearance against the single `.onDisappear` release.
    private func reconnectLiveSession() {
        guard activeConnection else { return }
        model.rearmRealtimeIfWanted()
        model.getBattery()
    }
}

// MARK: - Live leaves (each owns LiveState so a 1 Hz notify re-renders only the leaf — the Today pattern)

/// The header stats strip (device / battery / worn / last sync). Owns LiveState so battery + wear + sync
/// updates re-render only this row, never the whole console header.
private struct LiveHeaderStats: View {
    @EnvironmentObject private var live: LiveState
    let activeConnection: Bool
    /// Resolved by the parent (#2075), so the charge below can belong to the device being named.
    let activeIsWhoop: Bool
    /// #218: an Oura ring streams live HR WITHOUT a WHOOP bond, so `activeConnection` (which needs the bond)
    /// is false for it and the wear stat read "—" mid-stream. A live HR stream is itself the wear signal
    /// (Oura only emits PPG HR while worn). `streamingLiveHR` is Oura-only, so this never widens WHOOP.
    private var ringStreaming: Bool { live.connected && live.streamingLiveHR }
    private var liveLink: Bool { activeConnection || ringStreaming }

    /// The ACTIVE device's charge (#2075). A non-WHOOP active device never falls back to the strap's
    /// number: an em dash says "not reported", where the strap's charge under the ring's name is a
    /// confident lie, and was exactly what the report saw.
    private var batteryLabel: String {
        LiveConsoleReadout.batteryPercent(
            activeIsWhoop: activeIsWhoop, whoopPct: live.batteryPct, ringPct: live.ouraBatteryPct,
        ).map { "\($0)%" } ?? "—"
    }

    /// A streaming Oura ring is definitionally worn (PPG needs skin contact), and `worn` isn't reset on a
    /// source switch — so a stale `worn=false` from a prior WHOOP WRIST_OFF must not read "Off wrist"
    /// mid-stream. For WHOOP `ringStreaming` is always false, so this is just `live.worn`. #218.
    private var wornNow: Bool {
        // An Oura ring reports a precise live wear/charge state (live-HR presence + charger STATE + a
        // removal watchdog), so prefer it — it drops to not-worn the moment the ring is off the finger or
        // on the charger, unlike `ringStreaming`, which lingers. WHOOP has no such signal (ouraWearState
        // stays nil), so it keeps the bond-worn / stream fallback. #218.
        if let w = live.ouraWearState { return w == .worn }
        return live.worn || ringStreaming
    }

    var body: some View {
        HStack(alignment: .top, spacing: NoopMetrics.space3) {
            stat(String(localized: "Battery"), batteryLabel)
            stat(String(localized: "Worn"), liveLink ? (wornNow ? String(localized: "Yes") : String(localized: "No")) : "—")
            stat(String(localized: "Synced"), lastSyncLabel)
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
            Text(title)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
                .lineLimit(1)
            Text(value)
                .font(StrandFont.number(17))
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var lastSyncLabel: String { LiveSyncFormat.lastSyncLabel(live.lastSyncedAt) }
}

/// The console centrepiece's HR half: a live BPM ring (fills to the HR-zone fraction) with the
/// count-up numeral over it, the zone label, and the trust caption. Owns LiveState so the ~1 Hz HR notify
/// re-renders only this leaf. The ring replaces the old flat pulse-ring, the count-up number replaces
/// the CountUpText numeral.
private struct LiveHeartReadout: View {
    /// Resolved by the parent (#2075); this leaf does not re-derive it.
    let activeIsWhoop: Bool
    /// Resolved by the parent (#2305), same reason.
    let activeIsOura: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let hrMax: Int

    /// Smoothed, spike-filtered live HR from AppModel (median over a short window).
    private var displayHR: Int? { model.bpm }
    private var activeConnection: Bool { activeIsWhoop && live.connected && live.bonded }

    /// The live HR zone for the focal readout's colour world (presentation only). 0 = below Zone 1.
    private var liveZone: Int {
        guard let bpm = displayHR else { return 0 }
        return model.profile.hrZoneSet.zoneNumber(forBPM: Double(bpm))
    }

    /// The focal ring / numeral colour: the live HR-zone hue when streaming, the Effort world otherwise.
    private var hrTint: Color {
        guard displayHR != nil else { return StrandPalette.textTertiary }
        return liveZone >= 1 ? StrandPalette.hrZoneColor(liveZone) : StrandPalette.effortColor
    }

    /// The ring fill: HR as a fraction of the profile's max HR (nil = empty, no data yet).
    private var hrFrac: Double? {
        guard let bpm = displayHR, hrMax > 0 else { return nil }
        return max(0.02, min(1, Double(bpm) / Double(hrMax)))
    }

    @State private var shown: Double = 0

    var body: some View {
        let tint = hrTint
        return VStack(alignment: .center, spacing: NoopMetrics.space2) {
            Text("HEART RATE")
                .font(StrandFont.overline)
                .tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            ZStack {
                MetricRing(fraction: hrFrac, ramp: ScoreRamp(tint: tint), stroke: 11)
                    .frame(width: 210, height: 210)
                VStack(spacing: 0) {
                    // The big focal HR numeral counts up to the live value (the hero number); a crisp
                    // em-dash while there's no HR yet.
                    if displayHR != nil {
                        CountUpNumber(value: shown, font: StrandFont.rounded(68, weight: .semibold))
                            .foregroundStyle(tint)
                    } else {
                        Text("—")
                            .font(StrandFont.rounded(68, weight: .semibold))
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                    Text("bpm")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                    if liveZone >= 1 {
                        Text("ZONE \(liveZone)")
                            .font(StrandFont.overline)
                            .tracking(StrandFont.overlineTracking)
                            .foregroundStyle(tint)
                            .padding(.top, NoopMetrics.space1)
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(width: 210, height: 210)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(displayHR.map { "Heart rate \($0) beats per minute" } ?? "Heart rate not available")
            if let summary = signalTrustSummary {
                Text(summary)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { rollTo(displayHR) }
        .onChangeCompat(of: displayHR) { rollTo($0) }
    }

    /// Roll the count-up numeral to the new HR, matching the ring's fill animation.
    private func rollTo(_ v: Int?) {
        guard let v else { shown = 0; return }
        withAnimation(.easeOut(duration: 0.6)) { shown = Double(v) }
    }

    /// What the readout is waiting on, or nil once the stream is fully up and the number speaks for itself.
    private var signalTrustSummary: String? {
        if activeConnection && live.encryptedBond { return nil }
        if activeConnection { return String(localized: "Live heart rate is flowing; full strap controls need an encrypted bond.") }
        // A ring reads its OWN phase (#2305, #2304): `live.connected` here is whichever source last
        // wrote it, and under a ring parked in the nonce handshake it read "Connected, waiting for a
        // streaming state" for an hour (#2303). The ring's phase is what the console should say.
        if activeIsOura {
            let streaming = live.connected && live.streamingLiveHR
            if model.ouraLinkPhase == .authenticated, streaming { return nil }
            return LiveRingCopy.status(model.ouraLinkPhase, streaming: streaming)
        }
        if live.connected { return String(localized: "Connected, waiting for a streaming state.") }
        // The actionable "Scan and connect…" CTA now lives in `offlineConnectCallout` above the fold, so
        // this caption stays a calm empty-state descriptor rather than a second, competing CTA.
        return String(localized: "Live heart rate appears here once a strap is connected.")
    }
}

/// The console centrepiece's physiology half: rolling RMSSD and the latest R-R interval over the live
/// R-R thread. Owns LiveState so the ~1 Hz R-R notifies re-render only this leaf, never the whole
/// console. The raw frame / event proof lives on the Signal quality page.
private struct LivePhysiology: View {
    @EnvironmentObject private var live: LiveState
    /// Resolved by the parent (#2075). Passed rather than observed so this leaf keeps owning only
    /// LiveState, which is what makes the ~1 Hz R-R notifies re-render it alone.
    let activeIsWhoop: Bool

    private var activeConnection: Bool { activeIsWhoop && live.connected && live.bonded }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            HStack(alignment: .top, spacing: NoopMetrics.space3) {
                readout("RMSSD", rollingRMSSD.map { Int($0.rounded()) }, tint: StrandPalette.metricCyan,
                        spoken: "Rolling RMSSD")
                // The last interval only on a live strap link; the buffer is not cleared the instant
                // the link drops, and a stale number here would read as live.
                readout("R-R", activeConnection ? live.rr.last : nil,
                        tint: StrandPalette.textPrimary, spoken: "Last R-R interval")
            }
            rrTrace
        }
    }

    /// The recent R-R buffer as a liquid thread — the proof the console is genuinely live (a single HR
    /// number can look frozen; a moving trace can't). Empty state shows a calm caption.
    @ViewBuilder private var rrTrace: some View {
        let values = Array(live.rrRecent.suffix(18)).map(Double.init)
        if values.count >= 2 {
            // The liquid HR thread, tinted cyan for R-R — matches the Today live-HR trace.
            LiquidThread(bpm: values, tint: StrandPalette.metricCyan, height: 44, animated: true)
                .accessibilityHidden(true)
        } else {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                // A muted static tube so the strip reads as "waiting", not broken.
                LiquidTube(frac: 0, tint: StrandPalette.metricCyan, height: 12, animated: false)
                    .accessibilityHidden(true)
                Text("Waiting for R-R intervals.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
    }

    private func readout(_ label: String, _ value: Int?, tint: Color, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
            Text(verbatim: label)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.map(String.init) ?? "—")
                    .font(StrandFont.number(24))
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : tint)
                if value != nil {
                    Text("ms")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.map { "\(spoken) \($0) milliseconds" } ?? "\(spoken) not available")
    }

    /// A "feel" RMSSD over the recent R-R buffer — time-gap-unaware on purpose (a live indicator, not a
    /// clinical figure; it's blanked on disconnect by clearBiometrics). nil until ≥3 intervals land.
    private var rollingRMSSD: Double? {
        let values = Array(live.rrRecent.suffix(12)).map(Double.init)
        guard values.count >= 3 else { return nil }
        let diffs = zip(values.dropFirst(), values).map { $0 - $1 }
        let meanSquare = diffs.map { $0 * $0 }.reduce(0, +) / Double(diffs.count)
        return sqrt(meanSquare)
    }
}

/// The Signal Trust rail's tiles. Owns LiveState so the value + tint refresh re-renders only the rail.
private struct LiveSignalTrustRail: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let activeConnection: Bool
    /// Resolved by the parent (#2075): the battery tile below must describe the ACTIVE device.
    let activeIsWhoop: Bool

    /// The ACTIVE device's charge, or nil when it has not reported one.
    private var activeBatteryPct: Int? {
        LiveConsoleReadout.batteryPercent(
            activeIsWhoop: activeIsWhoop, whoopPct: live.batteryPct, ringPct: live.ouraBatteryPct,
        )
    }

    private var displayHR: Int? { model.bpm }
    /// Oura ring actively streaming live HR — trusted stream without a WHOOP bond, so `bonded` stays false.
    private var ringStreaming: Bool { live.connected && live.streamingLiveHR }
    /// #218: a live link for the wear stat = a WHOOP bond OR an Oura HR stream. Oura streams only while worn
    /// (PPG needs skin contact) and stops when removed, so `ringStreaming` doubles as its wear signal.
    private var liveLink: Bool { activeConnection || ringStreaming }
    /// Streaming ⟹ worn: keeps a stale `worn=false` (from a prior WHOOP WRIST_OFF, never reset on a source
    /// switch) from reading "Off wrist" while an Oura ring streams. For WHOOP `ringStreaming` is always
    /// false, so this is just `live.worn`. #218.
    private var wornNow: Bool {
        // An Oura ring reports a precise live wear/charge state (live-HR presence + charger STATE + a
        // removal watchdog), so prefer it — it drops to not-worn the moment the ring is off the finger or
        // on the charger, unlike `ringStreaming`, which lingers. WHOOP has no such signal (ouraWearState
        // stays nil), so it keeps the bond-worn / stream fallback. #218.
        if let w = live.ouraWearState { return w == .worn }
        return live.worn || ringStreaming
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: NoopMetrics.gap)],
                  spacing: NoopMetrics.gap) {
            ForEach(Array(signalTiles.enumerated()), id: \.element.id) { idx, tile in
                SignalTrustTile(tile: tile)
                    .staggeredAppear(index: idx)
            }
        }
    }

    private var connectionModeColor: Color {
        if (activeConnection && live.encryptedBond) || ringStreaming { return StrandPalette.accent }
        if activeConnection || live.connected { return StrandPalette.statusWarning }
        return StrandPalette.metricRose
    }

    private var batteryTint: Color {
        guard let pct = activeBatteryPct.map({ Double($0) }) else { return StrandPalette.textTertiary }
        if pct <= 15 { return StrandPalette.metricRose }
        if pct <= 30 { return StrandPalette.statusWarning }
        return StrandPalette.accent
    }

    private var rollingRMSSD: Double? {
        let values = Array(live.rrRecent.suffix(12)).map(Double.init)
        guard values.count >= 3 else { return nil }
        let diffs = zip(values.dropFirst(), values).map { $0 - $1 }
        let meanSquare = diffs.map { $0 * $0 }.reduce(0, +) / Double(diffs.count)
        return sqrt(meanSquare)
    }

    private var syncDetail: String {
        if let err = live.lastSyncError { return err }
        if live.backfilling { return String(localized: "\(live.decodedChunksThisSession) decoded, \(live.consoleChunksThisSession) console") }
        return live.lastSyncedAt == nil ? String(localized: "No completed offload yet") : String(localized: "Last offload completed")
    }

    private var signalTiles: [SignalTrustTile.Model] {
        [
            .init(title: String(localized: "Heart rate"),
                  value: displayHR.map { "\($0) bpm" } ?? String(localized: "Missing"),
                  detail: (activeConnection || ringStreaming) ? String(localized: "Streaming now") : String(localized: "No active stream"),
                  icon: "waveform.path.ecg",
                  tint: displayHR == nil ? StrandPalette.textTertiary : StrandPalette.accent,
                  frac: displayHR.map { min(1, Double($0) / Double(max(1, model.profile.hrMax))) }),
            .init(title: String(localized: "R-R intervals"),
                  value: live.rrRecent.isEmpty ? String(localized: "Missing") : String(localized: "\(live.rrRecent.count) recent"),
                  detail: rollingRMSSD.map { String(localized: "RMSSD \(Int($0.rounded())) ms") } ?? String(localized: "Needs interval frames"),
                  icon: "point.3.connected.trianglepath.dotted",
                  tint: live.rrRecent.isEmpty ? StrandPalette.textTertiary : StrandPalette.metricCyan,
                  frac: live.rrRecent.isEmpty ? nil : min(1, Double(live.rrRecent.count) / 30)),
            .init(title: String(localized: "Connection"),
                  value: activeConnection && live.encryptedBond ? String(localized: "Encrypted") : activeConnection ? String(localized: "Partial") : ringStreaming ? String(localized: "Streaming") : live.connected ? String(localized: "Connected") : String(localized: "Offline"),
                  detail: activeConnection && live.encryptedBond ? String(localized: "Controls unlocked") : ringStreaming ? String(localized: "Authenticated ring stream") : String(localized: "Standard HR is not a full bond"),
                  icon: "lock.shield",
                  tint: connectionModeColor,
                  frac: activeConnection && live.encryptedBond ? 1 : activeConnection ? 0.66 : ringStreaming ? 0.66 : live.connected ? 0.33 : nil),
            .init(title: String(localized: "History sync"),
                  value: live.backfilling ? String(localized: "\(live.syncChunksThisSession) chunks") : LiveSyncFormat.lastSyncLabel(live.lastSyncedAt),
                  detail: syncDetail,
                  icon: "clock.arrow.circlepath",
                  tint: live.backfilling ? StrandPalette.metricCyan : StrandPalette.textSecondary,
                  frac: live.backfilling ? 0.6 : (live.lastSyncedAt == nil ? nil : 1)),
            .init(title: String(localized: "Battery"),
                  value: activeBatteryPct.map { "\($0)%" } ?? String(localized: "Unknown"),
                  // "by strap" only when a strap is what reported it (#2075).
                  detail: live.charging == true ? String(localized: "Charging")
                          : activeIsWhoop ? String(localized: "Last reported by strap")
                          : String(localized: "Last reported by the ring"),
                  icon: "battery.75percent",
                  tint: batteryTint,
                  frac: activeBatteryPct.map { max(0.02, min(1, Double($0) / 100)) }),
            // Wear is only trustworthy on a live link: `worn` defaults true (LiveState) and is only
            // updated by WRIST_ON/OFF events, so while OFFLINE it would otherwise read a false-green
            // "On wrist". Gate the value AND tint on a live link (triage fix for PR#191).
            // #218: `liveLink` includes an Oura HR stream, not just a WHOOP bond — an Oura ring streams
            // with no bond, so this read "Unknown" mid-stream. Oura emits PPG HR only while worn (and stops
            // when removed), so the stream itself is the wear signal; `worn` stays at its default true for
            // Oura until its WEAR_EVENT is wired to `worn` (follow-up).
            .init(title: String(localized: "Wear state"),
                  value: liveLink ? (wornNow ? String(localized: "On wrist") : String(localized: "Off wrist")) : String(localized: "Unknown"),
                  detail: liveLink ? (wornNow ? String(localized: "Eligible for live physiology") : String(localized: "Wear the strap for scoring")) : String(localized: "Connect to read wear state"),
                  icon: "sensor.tag.radiowaves.forward",
                  tint: !liveLink ? StrandPalette.textTertiary : wornNow ? StrandPalette.accent : StrandPalette.statusWarning,
                  frac: !liveLink ? nil : (wornNow ? 1 : 0.25)),
            // The raw proof the stream is moving: the last frame type and strap event decoded.
            .init(title: String(localized: "Last frame"),
                  value: activeConnection ? (live.lastFrameType ?? "—") : String(localized: "Offline"),
                  detail: live.lastEvent.map { String(localized: "Event: \($0)") } ?? String(localized: "No events yet"),
                  icon: "dot.radiowaves.left.and.right",
                  tint: activeConnection && live.lastFrameType != nil ? StrandPalette.accent : StrandPalette.textTertiary,
                  frac: activeConnection && live.lastFrameType != nil ? 1 : nil)
        ]
    }
}

/// The active-workout live stats (HR / avg / peak / effort) + a liquid effort tube. Owns LiveState +
/// AppModel so the 1 Hz HR/effort refresh re-renders only this block.
private struct ActiveWorkoutLive: View {
    @EnvironmentObject private var model: AppModel
    let workout: AppModel.ActiveWorkout
    let effortScale: EffortScale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: NoopMetrics.gap) {
                stat("HR", model.bpm.map { "\($0)" } ?? "—",
                     tint: model.bpm == nil ? StrandPalette.textPrimary : StrandPalette.metricRose)
                stat(String(localized: "Avg"), workout.avgHr > 0 ? "\(workout.avgHr)" : "—")
                stat(String(localized: "Peak"), workout.peakHr > 0 ? "\(workout.peakHr)" : "—")
                stat(String(localized: "Effort"), UnitFormatter.effortDisplay(workout.liveStrain, scale: effortScale),
                     tint: ScoreRamp.effort.tip)
            }
            // A liquid effort tube — the live effort as a fraction of the 0–100 strain axis.
            LiquidTube(frac: max(0, min(1, workout.liveStrain / 100)),
                       tint: ScoreRamp.effort.tip, height: 10, animated: true)
                .accessibilityHidden(true)
        }
    }

    private func stat(_ title: String, _ value: String, tint: Color = StrandPalette.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            Text(value).font(StrandFont.number(17))
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The strap log + export controls + Test Centre link. Wrapped in the liquid frosted card style.
///
/// This observes `LiveState` rather than scoping anything: a published change there invalidates every
/// observer, so what this card controls is the COST of its own re-evaluation, not whether it happens.
private struct LiveLogCard: View {
    /// How many trailing lines the card RENDERS. The buffer stays `LiveState.maxLogLines` (5,000) and Copy /
    /// Save / the export still read all of it, so nothing is lost by drawing less.
    ///
    /// #2521: this card used to render the whole buffer in a non-lazy `VStack`, so every appended line built
    /// and diffed up to 5,000 rows while the visible viewport is 200pt, about fifteen lines. A history drain
    /// plus a re-score burst emits hundreds of lines a minute, and the 80%-of-a-core CPU limit is per
    /// process, so that cost landed on the main thread and the app was killed with `cpu_resource_fatal`
    /// while it was not even frontmost.
    private static let renderedTailLines = 200

    /// The log viewport's height: a peek in a card, most of the screen on the Strap log page.
    var logHeight: CGFloat = 200

    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var model: AppModel
    /// Backgrounded, nothing is on screen to keep current, and a `LiveState` publish still re-evaluates this
    /// body because an `ObservableObject` invalidates every observer on ANY published change, not only the
    /// property a view reads. So what is cut is the COST of that re-evaluation, which is what the CPU limit
    /// measures: roughly fifteen built rows instead of five thousand, and none at all here.
    ///
    /// Not free, to be exact about what remains: the header, the `Divider` and the `NavigationLink` are still
    /// built per line, and `NavigationLink(destination:)` constructs `TestCentreView()` eagerly, which
    /// evaluates its `@State` defaults (three `UserDefaults` reads). Microseconds against the five thousand
    /// `Text` views this removes, but the place to look first if a background cost survives this.
    ///
    /// Gated on `.background` rather than `!= .active` deliberately: `.inactive` is also when iOS takes the
    /// app-switcher snapshot, and blanking the log there would be visible for no benefit. The kill needs
    /// sustained non-frontmost CPU, which is `.background`.
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(CardAppearancePrefs.opacityKey) private var cardOpacityPercent = CardAppearancePrefs.defaultPercent
    private var cardOpacity: Double { max(0, min(1, Double(cardOpacityPercent) / 100)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("STRAP LOG").font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Spacer()
                // Export the log so people can attach it to a bug report (issue #17 — macOS users
                // had no way to share it). Copy → clipboard; Save… → a .txt file.
                Button("Copy") { copyStrapLog() }
                    .buttonStyle(.plain).font(StrandFont.mono).foregroundStyle(StrandPalette.accent)
                Button("Save…") { saveStrapLog() }
                    .buttonStyle(.plain).font(StrandFont.mono).foregroundStyle(StrandPalette.accent)
            }
            if scenePhase == .background {
                // Same height so returning to the app does not shift the card's layout.
                Color.clear.frame(height: logHeight)
            } else {
                logScroller
            }

            // Users look on Live first when something's wrong (#507/#509), so link straight into the
            // Test Centre diagnostic home, one tap from the log.
            Divider().overlay(StrandPalette.hairline)
            NavigationLink(destination: TestCentreView()) {
                HStack(spacing: 8) {
                    Image(icon: "testtube.2").foregroundStyle(StrandPalette.accent)
                    Text("Open Test Centre to report a bug").font(StrandFont.mono)
                        .foregroundStyle(StrandPalette.accent)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(StrandPalette.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Test Centre")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopPanelSurface(cornerRadius: 22, surfaceOpacity: cardOpacity))
    }

    /// The tail of the log, lazily.
    ///
    /// The slice comes from `LiveState.renderedTail`, which snapshots the buffer so a lazily-realized row
    /// cannot index a trimmed array. Its indices are ABSOLUTE positions in `live.log`, which is what makes
    /// them usable as identity: BETWEEN trims, appending a line leaves every other row's id alone, so SwiftUI adds one row
    /// and drops one instead of re-identifying the list. A trim still renumbers, because `Array.removeFirst`
    /// shifts every element down, but that is once per `LiveState.trimSlack` lines and now touches 200 ids
    /// rather than rebuilding 5,000 rows.
    ///
    /// The old `id: \.offset` over `Array(live.log.enumerated())` paid on every line instead: a fresh
    /// 5,000-element array allocated per body evaluation, and a non-lazy `VStack` that built every row even
    /// though the 200pt viewport shows about fifteen.
    ///
    /// `scrollTo` still addresses the true last index, which is always inside the tail.
    private var logScroller: some View {
        let tail = LiveState.renderedTail(live.log, tailLines: Self.renderedTailLines)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(tail.indices, id: \.self) { idx in
                        Text(tail[idx]).font(StrandFont.mono)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(idx)
                    }
                }
            }
            #if os(iOS)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            #endif
            .frame(height: logHeight)
            // On `logRevision`, not `log.count` (#2547). The revision is monotonic and ticks exactly once per
            // coalesced publish; the count plateaus while the ring trims, so it can stay equal across an
            // append and skip a scroll.
            .onChangeCompat(of: live.logRevision) { _ in
                if let last = live.log.indices.last { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
    }

    // MARK: - Strap-log export (issue #17 — let macOS users share the log for bug reports)

    // The strap-log text builder lives on LiveState (`exportableLogText()`) so the macOS Settings
    // shortcut shares the exact same output (#17 / #507). These stay as thin wrappers.
    private func copyStrapLog() {
        PlatformPasteboard.copy(live.exportableLogText())
    }

    private func saveStrapLog() {
        Task {
            // Settings (#507) and Test Centre fetch these extras before exporting; without them this
            // site wrote a same-named file silently missing the "Strap & data" + funnel sections, so
            // which button someone pressed changed what a triager received.
            let extra = await DebugDataDiagnostics.dynamicLines(repo: model.repo)
            FileExport.exportText(live.exportableLogText(extraHeaderLines: extra),
                                  suggestedName: FileExport.timestampedName("noop-strap-log", ext: "txt"))
        }
    }
}

// MARK: - Shared sync-label formatting

/// The "last sync" relative-time label — shared between the header stats and the Signal Trust rail so
/// both read identically.
private enum LiveSyncFormat {
    static func lastSyncLabel(_ ts: TimeInterval?) -> String {
        guard let ts else { return String(localized: "Never") }
        let date = Date(timeIntervalSince1970: ts)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Signal Trust tile

/// One card in the Signal Trust rail: a small liquid ring gauge + ALL-CAPS title, a coloured value,
/// and a one-line detail. The whole card is combined into a single accessibility element so VoiceOver
/// reads "Heart rate: 62 bpm. Streaming now." rather than three disjoint fragments.
private struct SignalTrustTile: View {
    @AppStorage(CardAppearancePrefs.opacityKey) private var cardOpacityPercent = CardAppearancePrefs.defaultPercent
    private var cardOpacity: Double { max(0, min(1, Double(cardOpacityPercent) / 100)) }

    struct Model: Identifiable {
        let title: String
        let value: String
        let detail: String
        let icon: String
        let tint: Color
        /// 0...1 fill for the tile's liquid gauge (nil = empty / no reading).
        let frac: Double?
        var id: String { title }
    }

    let tile: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                MetricRing(fraction: tile.frac, ramp: ScoreRamp(tint: tile.tint))
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text(tile.title.uppercased())
                    .font(StrandFont.overline)
                    .tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Spacer(minLength: 0)
            }
            Text(tile.value)
                .font(StrandFont.headline)
                .foregroundStyle(tile.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(tile.detail)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(minHeight: 112, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopPanelSurface(cornerRadius: 20, surfaceOpacity: cardOpacity))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(tile.title): \(tile.value). \(tile.detail)")
    }
}

// MARK: - Ring status copy (#2305)

/// One line per ring link phase, shared by the console centrepiece caption, the above-the-fold callout
/// and the controls row so the three never disagree about what the ring is doing.
enum LiveRingCopy {
    static func status(_ phase: OuraLiveSource.LinkPhase, streaming: Bool) -> String {
        switch phase {
        case .disconnected:   return String(localized: "Ring not connected.")
        case .connecting:     return String(localized: "Connecting to the ring…")
        case .authenticating: return String(localized: "Connected, authenticating…")
        case .authenticated:
            return streaming
                ? String(localized: "Live heart rate is flowing from the ring.")
                : String(localized: "Connected, waiting for live heart rate.")
        }
    }
}

// MARK: - List rows and pages

/// One row of a Live list: icon tile, title, optional detail, optional chevron. Shared by the action
/// rows (`LiveRow`) and the navigation rows, so both read identically.
private struct LiveRowLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: LocalizedStringKey
    let icon: String
    var detail: String? = nil
    var tint: Color = StrandPalette.accent
    var titleTint: Color = StrandPalette.textPrimary
    var showsChevron = false

    init(_ title: LocalizedStringKey, icon: String, detail: String? = nil,
         tint: Color = StrandPalette.accent, titleTint: Color = StrandPalette.textPrimary,
         showsChevron: Bool = false) {
        self.title = title; self.icon = icon; self.detail = detail
        self.tint = tint; self.titleTint = titleTint; self.showsChevron = showsChevron
    }

    var body: some View {
        HStack(spacing: NoopMetrics.space3) {
            IconTile(symbol: icon, tint: tint)
            VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                Text(title)
                    .font(StrandFont.body)
                    .foregroundStyle(titleTint)
                if let detail {
                    Text(detail)
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: NoopMetrics.space2)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(StrandFont.glyph(12, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, NoopMetrics.space4)
        .padding(.vertical, NoopMetrics.space3)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .combine)
    }
}

/// A tappable `LiveRowLabel`.
private struct LiveRow: View {
    let label: LiveRowLabel
    let action: () -> Void

    init(_ title: LocalizedStringKey, icon: String, detail: String? = nil,
         tint: Color = StrandPalette.accent, titleTint: Color = StrandPalette.textPrimary,
         showsChevron: Bool = false, action: @escaping () -> Void) {
        label = LiveRowLabel(title, icon: icon, detail: detail, tint: tint, titleTint: titleTint,
                             showsChevron: showsChevron)
        self.action = action
    }

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(LiquidPressStyle())
    }
}

/// Starts under the row titles, not the icons.
private struct LiveRowDivider: View {
    var body: some View {
        Divider().overlay(StrandPalette.hairline)
            .padding(.leading, NoopMetrics.space4 + NoopMetrics.compactControlSize + NoopMetrics.space3)
    }
}

/// The Signal quality page: one tile per signal that has to be current for the console to be trusted.
///
/// Pushing it makes `LiveView` disappear, which releases its realtime ref-count, so this page takes its
/// own while it is up; otherwise the R-R and frame tiles would freeze the moment it opened.
private struct LiveSignalQualityPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let activeIsWhoop: Bool
    @State private var holdsStream = false

    private var activeConnection: Bool { activeIsWhoop && live.connected && live.bonded }

    var body: some View {
        ScreenScaffold(title: "Signal quality") {
            LiveSignalTrustRail(activeConnection: activeConnection, activeIsWhoop: activeIsWhoop)
        }
        .onAppear {
            guard activeConnection, !holdsStream else { return }
            model.startRealtimeHR()
            holdsStream = true
        }
        .onDisappear {
            guard holdsStream else { return }
            model.stopRealtimeHR()
            holdsStream = false
        }
    }
}

/// The Strap log page: the log at full height, its export controls and the Test Centre link.
private struct LiveStrapLogPage: View {
    var body: some View {
        ScreenScaffold(title: "Strap log") {
            LiveLogCard(logHeight: 440)
        }
    }
}
