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
            large.padding(14)
        case .systemMedium:
            medium.padding(14)
        default:
            // systemSmall (and any future compact family)
            small.padding(14)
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

    /// Charge leads, Effort and Rest sit beside it. Three equal rings would be too small to read.
    private var small: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                scoreCell("Charge", text: snap.recovery.map(String.init), score: snap.recovery,
                          ramp: .charge(snap.recovery.map(Double.init)), outOf: 100, diameter: 84,
                          font: StrandFont.rounded(12, weight: .semibold))
                VStack(spacing: 4) {
                    scoreCell("Effort", text: effortText, score: snap.effort, ramp: .effort,
                              outOf: snap.effortWhoop == true ? 21 : 100, diameter: 40,
                              font: StrandFont.rounded(10, weight: .semibold), spacing: 1)
                    scoreCell("Rest", text: snap.rest.map(String.init), score: snap.rest, ramp: .rest,
                              outOf: 100, diameter: 40, font: StrandFont.rounded(10, weight: .semibold), spacing: 1)
                }
                .frame(width: 44)
            }
            Spacer(minLength: 0)
            vitalsFooter(compact: true)
        }
        .padding(2)
    }

    // MARK: - Home Screen: systemMedium

    /// Wider three-ring row with room for a fuller vitals footer (live HR + strap battery).
    private var medium: some View {
        VStack(spacing: 5) {
            scoreRings(diameter: 92, labelFont: StrandFont.rounded(12, weight: .semibold))
            Spacer(minLength: 0)
            vitalsFooter(compact: false)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Home Screen: systemLarge

    /// Rings on top, then the richer stat grid (HRV, RHR, live HR, battery) — "show me more".
    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            scoreRings(diameter: 96, labelFont: StrandFont.rounded(13, weight: .semibold))
            HStack(alignment: .top, spacing: 0) {
                statCell("HRV", value: snap.hrv.map { "\($0)" }, unit: "ms",
                         name: "Heart rate variability",
                         spoken: snap.hrv.map { "\($0) milliseconds" })
                statCell("Rest HR", value: snap.restingHr.map { "\($0)" }, unit: "bpm",
                         name: "Resting heart rate",
                         spoken: snap.restingHr.map { "\($0) beats per minute" })
                statCell("HR", value: snap.bpm.map { "\($0)" }, unit: "bpm",
                         name: "Heart rate",
                         spoken: snap.bpm.map { "\($0) beats per minute" })
                statCell("Battery", value: snap.batteryPct.map { "\($0)%" },
                         name: "Strap battery",
                         spoken: snap.batteryPct.map { "\($0) percent" })
            }
            .padding(12)
            .widgetPanel()
            StepsWeekPanel(steps: snap.steps, date: entry.date)
                .frame(maxHeight: .infinity)
        }
        .padding(4)
    }

    // MARK: - Shared pieces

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
            WidgetRing(value: text ?? "–", fraction: score.map { Double($0) / 100 }, ramp: ramp, showsPercent: false,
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

    /// Home-Screen footer: heart rate, HRV, strap battery, under the score rings.
    ///
    /// `heart.fill` is HR and `waveform.path.ecg` is HRV, which is the metric pairing the rest of the app
    /// uses — `TodayView` renders them as adjacent rows that way, and `DashboardCards`,
    /// `TodayCustomizationMetadata`, `MetricCatalog` and this extension's own Live Activity all agree.
    /// The two were inverted here from #1022 until #1795 reported it.
    ///
    /// The inversion was an easy one to make and is worth naming so it is not "corrected" back:
    /// `waveform.path.ecg` IS the right symbol for Live HR as a FEATURE — `RootView`, `RootTabView` and
    /// `HomeScreenQuickActions` all use it for the Live screen. As a METRIC icon it belongs to HRV, and
    /// this footer is the one place that renders both metrics side by side, where the collision is the
    /// entire problem: nothing here carries a text label, so the glyph is the only thing naming a number.
    private func vitalsFooter(compact: Bool) -> some View {
        HStack {
            vital(symbol: "heart.fill", text: snap.bpm.map(String.init),
                  name: "Heart rate", spoken: snap.bpm.map { "\($0) beats per minute" })
            Spacer()
            if !compact, let hrv = snap.hrv {
                vital(symbol: "waveform.path.ecg", text: "\(hrv)",
                      name: "Heart rate variability", spoken: "\(hrv) milliseconds")
                Spacer()
            }
            if !snap.bonded {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .foregroundStyle(ScoreRamp.charge(0).tip)
                    .accessibilityLabel(Text("Disconnected"))
            }
            vital(symbol: "battery.50", text: snap.batteryPct.map { "\($0)%" },
                  name: "Strap battery", spoken: snap.batteryPct.map { "\($0) percent" })
        }
        .font(StrandFont.rounded(12, weight: .semibold))
        .foregroundStyle(StrandPalette.textSecondary)
        .labelStyle(.titleAndIcon)
    }

    /// One footer vital. `spoken` is carried separately from the rendered `text` because VoiceOver gets
    /// neither of the two things a sighted reader uses here: the glyph that names the metric, and the
    /// unit, which the footer shows for none of them. Without this a reader hears "58", "64", "84 percent"
    /// — three anonymous numbers. Same reasoning as `accessoryScore`, which #1715 fixed for the lock
    /// screen; this footer predates it.
    ///
    /// Plain literals rather than `String(localized:)`, for the reason spelled out on `accessoryScore`:
    /// this extension does not carry the app's string catalog, so `String(localized:)` would look
    /// localized and render English anyway.
    private func vital(symbol: String, text: String?, name: LocalizedStringKey, spoken: String?) -> some View {
        Label(text ?? "–", systemImage: symbol)
            // Collapse first, like `accessoryScore` and `WidgetScoreRing` already do. A `Label` under
            // `.titleAndIcon` renders an image beside a text, so without this the bare number stays its
            // own element and whether the label below wins is SwiftUI container semantics rather than
            // something this file decides. Every other labelled graphic here ignores its children.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name))
            .accessibilityValue(Text(spoken ?? "No data"))
    }

    /// One labelled stat in the large grid — value over a caption, equal-width so the columns align.
    ///
    /// `name` and `spoken` exist because the on-screen caption is abbreviated for width and the unit is a
    /// separate view: read as-is, VoiceOver produces "64", "ms", "HRV" — three fragments, value before
    /// label, with "ms" and "bpm" spelled out letter by letter. Collapsing to one element lets the cell
    /// speak "Heart rate variability, 64 milliseconds". `spoken` falls back to the rendered value rather
    /// than to "No data", so a caller that omits it degrades to the old reading instead of lying.
    private func statCell(_ label: LocalizedStringKey, value: String?, unit: String? = nil,
                          tint: Color = StrandPalette.textPrimary,
                          name: LocalizedStringKey? = nil, spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "–")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : tint)
                if let unit, value != nil {
                    Text(unit).font(.caption2).foregroundStyle(StrandPalette.textTertiary)
                }
            }
            Text(label).font(StrandFont.rounded(11, weight: .semibold)).foregroundStyle(StrandPalette.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name ?? label))
        .accessibilityValue(Text(spoken ?? value ?? "No data"))
    }
}

struct NOOPWidget: Widget {
    let kind = "NOOPWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPProvider()) { entry in
            if #available(iOS 17.0, *) {
                NOOPWidgetView(entry: entry)
                    .containerBackground(for: .widget) { WidgetSky(date: entry.date) }
            } else {
                NOOPWidgetView(entry: entry)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName("NOOP")
        .description("Charge, Effort and Rest as score rings, plus live HR and strap battery at a glance.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryInline, .accessoryRectangular
        ])
        .contentMarginsDisabled()
    }
}
