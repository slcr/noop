import SwiftUI
import StrandDesign

/// Caffeine window (#526) — log a drink (espresso, cappuccino, tea…) and see a plain on-device
/// "still active" hint. OPT-IN, manual-first: nothing shows until the user logs an intake, and the
/// estimate is clearly framed as a rough guide from a ~5–6 h half-life decay, never a measurement or a
/// health claim. Reuses the journal logging patterns (UserDefaults-backed store, pill controls, NoopCard).
///
/// Honesty is enforced in the model (`CaffeineDecay` / `CaffeineLogStore`): a tapped drink carries its
/// TYPICAL amount (`CaffeineDrink.typicalMg`, and the copy says so), an Apple Health intake keeps its
/// logged dose, and the copy states it's a rough estimate from what was logged.
struct CaffeineLogCard: View {
    /// The shared UserDefaults-backed store (#949). Shared rather than owned here so the Apple Health
    /// import and this card write through the same instance — see `CaffeineLogStore.shared`.
    @ObservedObject private var store = CaffeineLogStore.shared

    /// Drives a live recompute of the estimate while the card is on screen (the decay is time-based).
    @State private var tick = Date()
    private let ticker = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    /// "When" for the next tap, in hours back from now (0 = now). Stays put between taps so several
    /// drinks from this morning can be logged in a row.
    @State private var hoursAgo = 0
    private let quickHoursAgo: [Int] = [0, 1, 2, 3]

    // PR#566 (mvanhorn) — caffeine cutoff window + late-intake nudge. OPT-IN (default OFF, manual-first):
    // when enabled, NOOP works back from the user's bedtime by the dose's decay lead and flags any logged
    // intake that lands past that cutoff, with a calm inline nudge. Persisted prefs (default bedtime
    // 23:00).
    @AppStorage(Self.cutoffEnabledKey) private var cutoffEnabled = false
    @AppStorage(Self.bedtimeMinutesKey) private var bedtimeMinutes = 23 * 60
    static let cutoffEnabledKey = "noop.caffeine.cutoffNudge"
    static let bedtimeMinutesKey = "noop.caffeine.bedtimeMinutes"

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Caffeine", overline: "Log")
            NoopCard(tint: StrandPalette.accent) {
                VStack(alignment: .leading, spacing: 12) {
                    activeHint

                    // PR#566 — the late-intake nudge sits right under the active hint when the cutoff is on
                    // and a logged intake is past it, so the timing warning is the first thing read.
                    lateIntakeNudge

                    Divider().overlay(StrandPalette.hairline)

                    whenRow
                    drinkGrid

                    Text("Uses a typical amount per drink and a 5 to 6 hour half-life. A rough guide, not a measurement.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !todayIntakes.isEmpty {
                        Divider().overlay(StrandPalette.hairline)
                        loggedList
                    }

                    Divider().overlay(StrandPalette.hairline)
                    cutoffSection
                }
            }
        }
        .onReceive(ticker) { tick = $0 }
    }

    // MARK: - Drinks

    /// Intakes logged on today's calendar day, newest first (the store keeps 48 h for the estimate).
    private var todayIntakes: [CaffeineIntake] {
        store.intakes.filter { Calendar.current.isDate($0.at, inSameDayAs: tick) }
    }

    private func todayCount(_ drink: CaffeineDrink) -> Int {
        todayIntakes.filter { $0.drink == drink }.count
    }

    /// When the next tapped drink was had: now or a few hours back. Falls back to a stacked layout when
    /// the label and pills don't fit one line (long translations), so a pill never wraps.
    private var whenRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                whenLabel
                Spacer()
                whenPills
            }
            VStack(alignment: .leading, spacing: 8) {
                whenLabel
                whenPills
            }
        }
    }

    private var whenLabel: some View {
        Text("When")
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textSecondary)
    }

    private var whenPills: some View {
        HStack(spacing: 6) {
            ForEach(quickHoursAgo, id: \.self) { h in
                pillButton(h == 0 ? "Now" : "\(h)h ago", selected: hoursAgo == h) { hoursAgo = h }
            }
        }
    }

    /// One tile per drink; a tap logs one serving at the chosen time. The badge counts today's servings.
    private var drinkGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
            ForEach(CaffeineDrink.allCases) { drink in
                drinkTile(drink)
            }
        }
    }

    private func drinkTile(_ drink: CaffeineDrink) -> some View {
        let count = todayCount(drink)
        return Button {
            let at = Calendar.current.date(byAdding: .hour, value: -hoursAgo, to: Date()) ?? Date()
            store.log(drink, at: at)
        } label: {
            VStack(spacing: 6) {
                Image(icon: drink.symbol)
                    .font(StrandFont.glyph(18, weight: .medium))
                    .foregroundStyle(count > 0 ? StrandPalette.accent : StrandPalette.textSecondary)
                    .frame(height: 22)
                Text(verbatim: drink.title)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, minHeight: 74)
            .padding(.horizontal, 4)
            .background(count > 0 ? StrandPalette.accent.opacity(0.10) : StrandPalette.surfaceInset,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(count > 0 ? StrandPalette.accent.opacity(0.45) : StrandPalette.hairline, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(verbatim: "\(count)×")
                        .font(StrandFont.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(StrandPalette.surfaceBase)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(StrandPalette.accent, in: Capsule())
                        .padding(6)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityLabel(Text(verbatim: drink.title))
        .accessibilityValue(Text("\(count) today"))
        .accessibilityHint(Text("Logs one"))
    }

    // MARK: - Cutoff window (PR#566) — bedtime + late-intake nudge

    /// The bedtime + cutoff controls: a toggle, and (when on) a bedtime picker plus the derived "stop after"
    /// time. OFF by default — nothing here surfaces or nags until the user opts in. The cutoff time itself is
    /// computed from the dose-decay lead (`CaffeineDecay.cutoffMinutesSinceMidnight`), so it's never a magic
    /// number and matches the "still active" math.
    @ViewBuilder private var cutoffSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cutoff before bed")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("Warn me when I log caffeine too close to bedtime. A timing guide from your own bedtime, not a measurement.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: $cutoffEnabled)
                    .labelsHidden().toggleStyle(.switch).tint(StrandPalette.accent)
                    .accessibilityLabel("Warn me about caffeine close to bedtime")
            }
            if cutoffEnabled {
                HStack {
                    Text("Bedtime")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer()
                    DatePicker("", selection: bedtimeBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .accessibilityLabel("Bedtime")
                }
                Text("Stop caffeine after about \(cutoffTimeLabel) to keep most of it cleared by \(timeLabel(bedtimeMinutes)).")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The late-intake nudge — shown only when the cutoff is ON and at least one logged intake (today) falls
    /// past the cutoff for the user's bedtime. Honest: it warns about TIMING ("may keep you up"), never a
    /// health claim, and it disappears the moment no logged intake is past cutoff.
    @ViewBuilder private var lateIntakeNudge: some View {
        if cutoffEnabled, latePastCutoffCount > 0 {
            HStack(alignment: .top, spacing: 8) {
                Image(icon: "moon.zzz")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .accessibilityHidden(true)
                Text(lateNudgeText)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .background(StrandPalette.statusWarning.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    /// Count of logged intakes whose local time-of-day is past the bedtime cutoff. Uses the shared decay
    /// model's `isPastCutoff` so the UI and the cutoff math can't drift. Each intake's wall-clock minute is
    /// compared against the cutoff derived from the user's bedtime.
    private var latePastCutoffCount: Int {
        store.intakes.filter { intake in
            // Last night's cup still counts in the morning; older ones are kept for the timeline only.
            tick.timeIntervalSince(intake.at) < CaffeineLogStore.retentionHours * 3600 &&
            CaffeineDecay.isPastCutoff(intakeMinutes: minutesSinceMidnight(intake.at),
                                       bedtimeMinutes: bedtimeMinutes)
        }.count
    }

    private var lateNudgeText: String {
        let n = latePastCutoffCount
        // Whole-phrase variants per count so translators see complete sentences (never a stitched lead).
        return n == 1
            ? String(localized: "A logged caffeine is past your bedtime cutoff. It may still be on board and keep you up. Just a timing heads-up.")
            : String(localized: "\(n) logged caffeines are past your bedtime cutoff. They may still be on board and keep you up. Just a timing heads-up.")
    }

    /// The cutoff time-of-day label, derived from bedtime minus the dose-decay lead (shared model).
    private var cutoffTimeLabel: String {
        timeLabel(CaffeineDecay.cutoffMinutesSinceMidnight(bedtimeMinutes: bedtimeMinutes))
    }

    /// Local minutes-since-midnight for a logged intake's wall-clock time.
    private func minutesSinceMidnight(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Bridges the minutes-since-midnight bedtime pref to the DatePicker's Date.
    private var bedtimeBinding: Binding<Date> {
        Binding(
            get: {
                var c = DateComponents()
                c.hour = bedtimeMinutes / 60
                c.minute = bedtimeMinutes % 60
                return Calendar.current.date(from: c) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                bedtimeMinutes = min(max((c.hour ?? 23) * 60 + (c.minute ?? 0), 0), 24 * 60 - 1)
            }
        )
    }

    private func timeLabel(_ minutes: Int) -> String {
        var c = DateComponents()
        c.hour = minutes / 60
        c.minute = minutes % 60
        let date = Calendar.current.date(from: c) ?? Date()
        return Self.cutoffTimeFormatter.string(from: date)
    }

    /// #1821: routed through AppClock so the Clock format setting reaches this label. Was a `static
    /// let`, which would have frozen the reader's choice at first use until the app relaunched.
    private static var cutoffTimeFormatter: DateFormatter { AppClock.hourMinuteFormatter() }

    // MARK: - Active hint

    /// The "caffeine still active" readout. Computed from the logged intakes via the decay model. Shows
    /// an mg estimate only when at least one active intake had a known amount; otherwise it's worded
    /// without a number (honest: we don't fabricate a dose). Renders a calm "all clear" line when nothing
    /// is active so the card always reads as live, never blank.
    @ViewBuilder private var activeHint: some View {
        let est = store.estimate()
        if est.hasActive {
            VStack(alignment: .leading, spacing: 4) {
                Text(activeTitle(est))
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(activeDetail(est))
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(store.intakes.isEmpty
                 ? "No caffeine logged yet. Tap a drink below."
                 : "Estimated mostly cleared. Nothing logged is likely still active.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func activeTitle(_ est: CaffeineActiveEstimate) -> String {
        if let mg = est.totalRemainingMg {
            return String(localized: "About \(Int(mg.rounded())) mg may still be active")
        }
        return String(localized: "Caffeine may still be active")
    }

    /// Whole-phrase variants per combination (recent-intake line and/or multi-intake line) so
    /// translators always see a complete sentence rather than joined fragments.
    private func activeDetail(_ est: CaffeineActiveEstimate) -> String {
        let recent = est.hoursSinceMostRecentActive.map(hoursLabel)
        let count = est.activeIntakeCount
        switch (recent, count > 1) {
        case (let r?, true):
            return String(localized: "most recent intake about \(r) ago · \(count) intakes still in the estimate. Rough guide only, based on what you logged.")
        case (let r?, false):
            return String(localized: "most recent intake about \(r) ago. Rough guide only, based on what you logged.")
        case (nil, true):
            return String(localized: "\(count) intakes still in the estimate. Rough guide only, based on what you logged.")
        case (nil, false):
            return String(localized: "Rough guide only, based on what you logged.")
        }
    }

    private func hoursLabel(_ hrs: Double) -> String {
        if hrs < 1 { return String(localized: "under an hour") }
        let rounded = Int(hrs.rounded())
        return rounded == 1 ? String(localized: "1 hour") : String(localized: "\(rounded) hours")
    }

    // MARK: - Logged list

    @ViewBuilder private var loggedList: some View {
        Text("Logged today")
            .font(StrandFont.caption)
            .foregroundStyle(StrandPalette.textTertiary)
        ForEach(todayIntakes) { intake in
            HStack {
                Text(intakeLabel(intake))
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer()
                // No remove control on an imported intake (#949): the next sync re-reads the same window
                // from Apple Health and would bring it straight back, so offering the button would be
                // offering something NOOP cannot honour. Remove it where it was logged.
                if intake.isImported {
                    Text("Apple Health")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                } else {
                    Button {
                        store.remove(intake.id)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.statusCritical)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove caffeine intake at \(Self.timeFormatter.string(from: intake.at))")
                }
            }
        }
    }

    private func intakeLabel(_ intake: CaffeineIntake) -> String {
        let time = Self.timeFormatter.string(from: intake.at)
        if let drink = intake.drink {
            return String(localized: "\(time) · \(drink.title)")
        }
        if let mg = intake.mg {
            return String(localized: "\(time) · \(Int(mg.rounded())) mg")
        }
        return String(localized: "\(time) · amount not logged")
    }

    // MARK: - Controls

    private func pillButton(_ label: LocalizedStringKey, selected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(StrandFont.footnote)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(selected ? StrandPalette.surfaceBase : StrandPalette.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(selected ? StrandPalette.accent : StrandPalette.surfaceInset, in: Capsule())
                .overlay(Capsule().stroke(selected ? StrandPalette.accent : StrandPalette.hairline,
                                          lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// #1821: routed through AppClock so the Clock format setting reaches this label. Was a `static
    /// let`, which would have frozen the reader's choice at first use until the app relaunched.
    private static var timeFormatter: DateFormatter { AppClock.hourMinuteFormatter() }
}
