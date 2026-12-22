import WidgetKit
import SwiftUI
import StrandDesign

/// Timeline entry backed by the latest `WidgetSnapshot` the app published into the App Group.
struct NOOPEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct NOOPProvider: TimelineProvider {
    func placeholder(in context: Context) -> NOOPEntry {
        NOOPEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NOOPEntry) -> Void) {
        let fallback: WidgetSnapshot = context.isPreview ? .placeholder : .unavailable
        completion(NOOPEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? fallback))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NOOPEntry>) -> Void) {
        // Gallery previews use `placeholder(in:)` / getSnapshot's preview branch. A real timeline
        // with no shared snapshot must show missing data honestly, never plausible sample numbers.
        let snap = WidgetSnapshot.load() ?? .unavailable
        // Refresh roughly every 15 minutes; the app also forces a reload when it publishes fresh data.
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [NOOPEntry(date: Date(), snapshot: snap)], policy: .after(next)))
    }
}

/// The glanceable widget — the iOS analogue of the macOS menu-bar extra.
/// Home Screen families mirror Today's hero trio (Charge · Effort · Rest) as score rings. Lock Screen
/// accessories are compact: a single line, a gauge, or the rectangular glyph-over-value trio.
struct NOOPWidgetView: View {
    @Environment(\.widgetFamily) private var family
    /// `.fullColor` on the home screen and in the gallery; `.vibrant` or `.accented` on the lock screen,
    /// where the system desaturates any colour it is handed. The accessory cells check this rather than
    /// tinting unconditionally — see `accessoryScore`.
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: NOOPEntry

    private var snap: WidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .accessoryCircular:
            recoveryGauge
        case .accessoryInline:
            Text(inlineText)
        case .accessoryRectangular:
            rectangular
        case .systemLarge:
            large.padding(16)
        case .systemMedium:
            medium.padding(16)
        default:
            // systemSmall (and any future compact family)
            small.padding(16)
        }
    }

    // MARK: - Colours (match Today's GlowRing domain constants)

    private var chargeColor: Color {
        snap.recovery.map { NoopVisualStyle.chargeRing(Double($0)) } ?? StrandPalette.textTertiary
    }

    private var effortColor: Color {
        snap.effort != nil ? ScoreRamp.effort.tip : StrandPalette.textTertiary
    }

    private var restColor: Color {
        snap.rest != nil ? ScoreRamp.rest.tip : StrandPalette.textTertiary
    }

    /// Effort centre/accessory text: pre-formatted #313 display when present, else whole-number 0–100.
    private var effortText: String? {
        snap.effortDisplay ?? snap.effort.map(String.init)
    }

    private var inlineText: String {
        var parts: [String] = []
        if let r = snap.recovery { parts.append("Charge \(r)%") }
        if let b = snap.bpm { parts.append("\(b) bpm") }
        return parts.isEmpty ? "NOOP" : parts.joined(separator: " · ")
    }

    // MARK: - Lock Screen accessories

    private var recoveryGauge: some View {
        Gauge(value: Double(snap.recovery ?? 0), in: 0...100) {
            Image(systemName: "heart.fill")
        } currentValueLabel: {
            Text(snap.recovery.map { "\($0)" } ?? "–")
        }
        .gaugeStyle(.accessoryCircular)
        .tint(chargeColor)
    }

    /// Lock-Screen rectangular accessory: Charge · Effort · Rest, same trio as the Home Screen rings.
    private var rectangular: some View {
        // The lock screen gives this family roughly 72pt of height for everything. A "NOOP" title spent
        // a whole row of that restating which widget the user chose to add, leaving the three scores —
        // the only reason to add it — squeezed underneath. The title is gone and the heart-rate line is
        // now conditional, so with no live HR the scores get the entire area.
        VStack(spacing: 2) {
            if let bpm = snap.bpm {
                Text("\(bpm) bpm")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(alignment: .top, spacing: 0) {
                accessoryScore("Charge", symbol: "figure.mind.and.body",
                               text: snap.recovery.map { "\($0)%" }, tint: chargeColor)
                accessoryScore("Effort", symbol: "figure.strengthtraining.traditional",
                               text: effortText, tint: effortColor)
                accessoryScore("Rest", symbol: "moon.fill",
                               text: snap.rest.map { "\($0)%" }, tint: restColor)
            }
        }
    }

    /// One score cell. On the LOCK SCREEN the domain tint is deliberately dropped; it survives only
    /// where the system actually renders full colour, which for this family means a gallery preview.
    ///
    /// Lock-screen widgets render in `.vibrant` (or `.accented`), where the system desaturates whatever
    /// colour it is given and maps it onto the wallpaper. A domain colour handed to it does not survive
    /// as that colour — it lands as an arbitrary grey whose luminance nobody chose, so Charge, Effort and
    /// Rest stopped being distinguishable AND stopped being legible. `.primary`/`.secondary` are the two
    /// levels the system is designed to map, so the value reads at full strength and the glyph above it
    /// recedes, which is the hierarchy the tint was there to express in the first place.
    ///
    /// The `.fullColor` branch is defensive rather than hot: this family renders `.vibrant` on the lock
    /// screen and in StandBy, so the tint realistically only reaches a gallery preview.
    private func accessoryScore(_ label: String, symbol: String, text: String?, tint: Color) -> some View {
        VStack(spacing: 1) {
            // Glyph over value, the shape the request asked for. A 9pt word under each number was
            // spending scarce height on text nobody needs twice — the icons carry the metric identity.
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(renderingMode == .fullColor
                                 ? AnyShapeStyle(StrandPalette.textTertiary)
                                 : AnyShapeStyle(HierarchicalShapeStyle.secondary))
            Text(text ?? "–")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(scoreStyle(hasValue: text != nil, tint: tint))
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        // An icon says nothing to VoiceOver, and the word it replaced was the only thing naming this
        // metric. Collapse the cell to one element that still speaks "Charge, 68 percent".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        // Plain literal, not String(localized:). This extension's sources are StrandiOSWidgets +
        // StrandiOSShared only — Strand/Resources/Localizable.xcstrings is NOT in the target, and
        // String(localized:) resolves against Bundle.main, which for an app extension is the extension's
        // own bundle. It would compile, look localized, and render English in every locale. Every other
        // string in this file is a bare literal for the same reason: the widget is not localized yet.
        .accessibilityValue(Text(text ?? "No data"))
    }

    private func scoreStyle(hasValue: Bool, tint: Color) -> AnyShapeStyle {
        // Spelled out rather than leaning on leading-dot inference through AnyShapeStyle's generic
        // init, which is the kind of expression that type-checks in a playground and not in a build.
        guard renderingMode == .fullColor else {
            return hasValue ? AnyShapeStyle(HierarchicalShapeStyle.primary)
                            : AnyShapeStyle(HierarchicalShapeStyle.secondary)
        }
        return hasValue ? AnyShapeStyle(tint) : AnyShapeStyle(StrandPalette.textTertiary)
    }

    // MARK: - Home Screen: systemSmall

    /// Charge as the ring, Effort and Rest as numbers. The wider sizes draw all three.
    private var small: some View {
        VStack(spacing: 8) {
            scoreCell("Charge", text: snap.recovery.map(String.init), score: snap.recovery,
                      ramp: .charge(snap.recovery.map(Double.init)), outOf: 100, diameter: 92,
                      font: StrandFont.rounded(13, weight: .semibold), spacing: 3)
            HStack(spacing: 14) {
                reading("figure.strengthtraining.traditional", effortText, tint: NoopVisualStyle.iconOrange, name: "Effort")
                reading("moon.fill", snap.rest.map(String.init), tint: NoopVisualStyle.iconViolet, name: "Rest")
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Home Screen: systemMedium

    private var medium: some View {
        VStack(spacing: 10) {
            scoreRings(diameter: 84, labelFont: StrandFont.rounded(12, weight: .semibold))
            HStack(spacing: 0) {
                reading("waveform.path.ecg", snap.hrv.map(String.init), unit: "ms", tint: NoopVisualStyle.iconViolet,
                        name: "Heart rate variability").frame(maxWidth: .infinity)
                reading("heart.fill", snap.restingHr.map(String.init), unit: "bpm", tint: NoopVisualStyle.iconRed,
                        name: "Resting heart rate").frame(maxWidth: .infinity)
                reading("battery.75percent", snap.batteryPct.map { "\($0)" }, unit: "%", tint: NoopVisualStyle.iconGreen,
                        name: "Strap battery").frame(maxWidth: .infinity)
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Home Screen: systemLarge

    /// The rings, then the readings behind them as a short list.
    private var large: some View {
        VStack(spacing: 0) {
            scoreRings(diameter: 96, labelFont: StrandFont.rounded(13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            statRow("HRV", symbol: "waveform.path.ecg", tint: NoopVisualStyle.iconViolet, value: snap.hrv.map { "\($0)" }, unit: "ms",
                    name: "Heart rate variability", spoken: snap.hrv.map { "\($0) milliseconds" })
            statRow("Resting HR", symbol: "heart.fill", tint: NoopVisualStyle.iconRed, value: snap.restingHr.map { "\($0)" }, unit: "bpm",
                    name: "Resting heart rate", spoken: snap.restingHr.map { "\($0) beats per minute" })
            statRow("Sleep", symbol: "moon.fill", tint: NoopVisualStyle.iconBlue, value: slept, unit: "", name: "Sleep", spoken: slept)
            statRow("Steps", symbol: "figure.walk", tint: NoopVisualStyle.mint, value: walked, unit: "", name: "Steps", spoken: walked)
            statRow("Strap battery", symbol: "battery.75percent", tint: NoopVisualStyle.iconGreen, value: snap.batteryPct.map { "\($0)" }, unit: "%",
                    name: "Strap battery", spoken: snap.batteryPct.map { "\($0) percent" })
        }
        .padding(4)
    }

    /// Last night only; the sleep widget names an older night, this row has no room to.
    private var slept: String? {
        snap.sleep.flatMap { $0.day == WidgetSnapshot.localDayNumber(entry.date) ? duration($0.asleepMin) : nil }
    }

    private var walked: String? { snap.steps.week(entry.date)[6]?.formatted() }

    // MARK: - Shared pieces

    /// A number with its symbol, for the readings beside the rings.
    private func reading(_ symbol: String, _ value: String?, unit: String = "", tint: Color,
                         name: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .widgetAccentable()
            Text(value ?? "–")
                .font(StrandFont.rounded(14, weight: .bold))
                .foregroundStyle(value == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
            if value != nil, !unit.isEmpty {
                Text(verbatim: unit)
                    .font(StrandFont.rounded(11, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(value.map { Text(verbatim: "\($0) \(unit)") } ?? Text("No data"))
    }

    /// The Today hero trio as static score rings (widget-safe: no draw-in animation / onAppear race).
    /// Order matches TodayView: Charge · Effort · Rest. Each cell is honest-null ("–") until scored.
    private func scoreRings(diameter: CGFloat, labelFont: Font) -> some View {
        HStack(alignment: .top, spacing: 0) {
            scoreCell("Charge", text: snap.recovery.map(String.init), score: snap.recovery,
                      ramp: .charge(snap.recovery.map(Double.init)), outOf: 100, diameter: diameter, font: labelFont)
            // Fill is always the stored 0–100 axis so WHOOP 0–21 and native 0–100 agree on arc length.
            scoreCell("Effort", text: effortText, score: snap.effort,
                      ramp: .effort, outOf: snap.effortWhoop == true ? 21 : 100, diameter: diameter, font: labelFont)
            scoreCell("Rest", text: snap.rest.map(String.init), score: snap.rest,
                      ramp: .rest, outOf: 100, diameter: diameter, font: labelFont)
        }
        .frame(maxWidth: .infinity)
    }

    private func scoreCell(_ label: LocalizedStringKey, text: String?, score: Int?, ramp: ScoreRamp, outOf: Int,
                           diameter: CGFloat, font: Font, spacing: CGFloat = 4) -> some View {
        VStack(spacing: spacing) {
            WidgetRing(value: text ?? "–", fraction: score.map { Double($0) / 100 }, ramp: ramp,
                       diameter: diameter)
            Text(label)
                .font(font)
                .foregroundStyle(StrandPalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(text.map { Text("\($0) out of \(outOf)") } ?? Text("No data"))
    }

    /// `name` and `spoken` keep VoiceOver from reading an abbreviation and a spelled-out unit.
    private func statRow(_ label: LocalizedStringKey, symbol: String, tint: Color, value: String?, unit: String,
                         name: LocalizedStringKey, spoken: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .widgetAccentable()
                .frame(width: 24, alignment: .leading)
            Text(label)
                .font(StrandFont.rounded(14, weight: .medium))
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 8)
            Text(value ?? "–")
                .font(StrandFont.rounded(18, weight: .semibold))
                .foregroundStyle(value == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
            if value != nil, !unit.isEmpty {
                Text(verbatim: unit)
                    .font(StrandFont.rounded(12, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
        .lineLimit(1)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) {
            Rectangle().fill(StrandPalette.textPrimary.opacity(0.08)).frame(height: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(spoken ?? "No data"))
    }
}

struct NOOPWidget: Widget {
    let kind = "NOOPWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPProvider()) { entry in
            if #available(iOS 17.0, *) {
                NOOPWidgetView(entry: entry)
                    .containerBackground(for: .widget) { WidgetSurface(ramp: entry.snapshot.recovery.map { .charge(Double($0)) }) }
            } else {
                NOOPWidgetView(entry: entry)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName("NOOP")
        .description("Charge, Effort and Rest as score rings.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryInline, .accessoryRectangular
        ])
        .contentMarginsDisabled()
    }
}
