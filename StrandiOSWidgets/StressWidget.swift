import StrandDesign
import SwiftUI
import WidgetKit

/// Home-screen widget: today's stress as the intraday curve the Stress screen draws (#2040).
///
/// Drawn as stroked `Path`s, resolution-independent. What is shared with the app is `StressTrace` — the fixed domain, the
/// gap rule, the band threshold and the tick choices — because those are the same reading of the same
/// day.
///
/// Honest-blank throughout: an unscored hour is a GAP rather than an interpolation,
/// an hour the motion gate masked gets a faint mark along the base instead of a score, and a day with
/// nothing scored shows no chart at all rather than a flat line at zero.
struct StressEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct StressProvider: TimelineProvider {
    func placeholder(in context: Context) -> StressEntry {
        StressEntry(date: Date(), snap: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (StressEntry) -> Void) {
        completion(StressEntry(date: Date(), snap: WidgetSnapshot.load() ?? (context.isPreview ? .placeholder : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StressEntry>) -> Void) {
        let entry = StressEntry(date: Date(), snap: WidgetSnapshot.load())
        // Half an hour, where the heart-rate widget takes fifteen minutes. This curve gains at most one
        // point an hour, so a tighter net would spend budget on entries identical to the one before it.
        // The app reloads timelines when it scores an hour, so this is only the safety net for when it
        // is not running — and it also carries the card across midnight, when the day number changes and
        // yesterday's curve stops being drawn.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())
            ?? Date().addingTimeInterval(1_800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

/// The curve: every contiguous run of scored hours as its own subpath.
///
/// Runs rather than one path because an unscored hour is a hole, and a line drawn across it would
/// invent a reading. When `filled` each run is closed to the baseline SEPARATELY, so the area cannot
/// spread under hours that were never scored, which would undo the gap the broken line exists to draw.
private struct StressCurveShape: Shape {
    let series: [StressPoint]
    let filled: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for run in StressTrace.segments(series, width: rect.width, height: rect.height) {
            guard let first = run.first else { continue }
            if run.count == 1 {
                // A run of one hour is not a line. A dot says "one scored hour"; an empty box says
                // "no data", and those are different things.
                guard !filled else { continue }
                let r: CGFloat = 2.5
                path.addEllipse(in: CGRect(x: max(first.x, r) - r, y: first.y - r,
                                           width: r * 2, height: r * 2))
                continue
            }
            path.move(to: CGPoint(x: first.x, y: first.y))
            for p in run.dropFirst() { path.addLine(to: CGPoint(x: p.x, y: p.y)) }
            if filled {
                path.addLine(to: CGPoint(x: run[run.count - 1].x, y: rect.maxY))
                path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
                path.closeSubpath()
            }
        }
        return path
    }
}

/// The hours sitting in the HIGH band, dotted above the line as the screen marks them.
private struct StressHighDotsShape: Shape {
    let series: [StressPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r: CGFloat = 2
        for p in StressTrace.highPoints(series, width: rect.width, height: rect.height) {
            // Lifted clear of the stroke so a dot is never half-hidden under the line it marks.
            let y = max(p.y - 5, r)
            path.addEllipse(in: CGRect(x: min(max(p.x, r), rect.maxX - r) - r, y: y - r,
                                       width: r * 2, height: r * 2))
        }
        return path
    }
}

/// The stretches the motion gate masked, marked along the base rather than scored.
private struct StressMovingMarksShape: Shape {
    let series: [StressPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // A span arrives covering its hours edge to edge, so the only width left to decide is the
        // FLOOR, for a degenerate series with no width to spread across. It is the width the mark used
        // to have unconditionally, kept so the smallest mark is no less visible than before.
        let minWidth: CGFloat = 6
        let radius = rect.height / 2
        for span in StressTrace.movingSpans(series, width: rect.width) {
            let lo = min(max(span.lowerBound, 0), rect.width)
            let hi = min(max(span.upperBound, 0), rect.width)
            // Floored by GROWING right, then left if that ran into the edge, so a mark at either end
            // of the day keeps its width instead of being trimmed away by the box.
            let x1 = max(hi, min(lo + minWidth, rect.width))
            let x0 = min(lo, max(x1 - minWidth, 0))
            path.addRoundedRect(
                in: CGRect(x: x0, y: rect.minY, width: x1 - x0, height: rect.height),
                cornerSize: CGSize(width: radius, height: radius),
            )
        }
        return path
    }
}

struct StressWidgetView: View {
    let entry: StressEntry
    /// Resolved on read, so a curve scored for a day that is over is dropped rather than drawn. Measured
    /// from `entry.date` rather than `Date()` because WidgetKit renders an entry at ITS date, which is
    /// the same reasoning the heart-rate widget's prune follows.
    private var series: [StressPoint] {
        entry.snap?.stressCurve(now: entry.date) ?? []
    }
    private var stats: StressTrace.Stats? { StressTrace.stats(series) }
    private var latest: Double? { series.last(where: { $0.level != nil })?.level }

    // Calm, steady and tense in the score ramps' own colours.
    private var calm: ScoreRamp { .rest }
    private var steady: ScoreRamp { .age(.younger) }
    private var tense: ScoreRamp { .effort }

    /// Vertical, because `StressTrace.segments` maps the score onto Y off a FIXED domain: height already
    /// encodes level, so one top-to-bottom gradient paints every run the colour its own score deserves.
    /// The screen's ramp read upward.
    private var rampGradient: LinearGradient {
        LinearGradient(colors: [tense.tip, steady.tip, calm.tip], startPoint: .top, endPoint: .bottom)
    }

    private var level: (ramp: ScoreRamp, name: LocalizedStringKey) {
        switch latest ?? 0 {
        case ..<1: return (calm, "LOW")
        case ..<StressTrace.highBandFloor: return (steady, "MEDIUM")
        default: return (tense, "HIGH")
        }
    }

    private var readout: some View {
        VStack(spacing: 0) {
            WidgetRing(value: latest.map { StressTrace.formatLevel($0) } ?? "—",
                       fraction: latest.map { $0 / StressTrace.domainMax },
                       ramp: level.ramp, showsPercent: false)
                .padding(.bottom, 4)
            Text("Stress")
                .font(StrandFont.rounded(18, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
            if latest != nil {
                Text(level.name)
                    .font(StrandFont.rounded(11, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary.opacity(0.75))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 112)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var panel: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let stats, let peak = stats.peak.level {
                HStack(spacing: 4) {
                    Text("Peak").font(StrandFont.rounded(13, weight: .bold)).foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: 4)
                    // Data, not copy: the only word with a translation is "Peak".
                    Text(verbatim: StressTrace.formatLevel(peak) + " · " + Date(timeIntervalSince1970: TimeInterval(stats.peak.ts))
                        .formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                StressCurveChart(series: series, ramp: rampGradient, fillTint: steady.tip, dotTint: tense.tip)
                StressTimeAxis(series: series)
            } else {
                Text("No stress reading yet today")
                    .foregroundStyle(StrandPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .font(StrandFont.rounded(11, weight: .semibold))
        .padding(10)
        .widgetPanel()
    }

    var body: some View {
        HStack(spacing: 12) {
            readout
            panel
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .widgetCanvas { WidgetScene(name: "widgetDesert") }
    }

    /// One spoken sentence rather than a run of loose numbers, the same choice the heart-rate widget
    /// makes. `String(localized:)` rather than bare literals: the audit matches a literal sitting
    /// immediately after `.accessibilityLabel(`, and this is a computed property, so hardcoded English
    /// here would ship to every locale with the gate green.
    private var accessibilityText: String {
        guard let latest else { return String(localized: "Stress, no reading today") }
        let now = StressTrace.formatLevel(latest)
        guard let stats, let peak = stats.peak.level else {
            return String(localized: "Stress \(now) of 3")
        }
        let peakText = StressTrace.formatLevel(peak)
        let meanText = StressTrace.formatLevel(stats.mean)
        return String(localized: "Stress \(now) of 3, average \(meanText), peak \(peakText)")
    }
}

/// The chart: fill, stroke, high-band dots, and the movement strip beneath them.
///
/// The marks get their OWN row rather than a reserved band inside the chart's coordinate space:
/// a `VStack` gives each part its own rect and the arithmetic
/// disappears.
private struct StressCurveChart: View {
    let series: [StressPoint]
    let ramp: LinearGradient
    let fillTint: Color
    let dotTint: Color

    private var hasMarks: Bool { series.contains(where: \.moving) }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                StressCurveShape(series: series, filled: true)
                    .fill(LinearGradient(
                        colors: [fillTint.opacity(0.3), fillTint.opacity(0)],
                        startPoint: .top, endPoint: .bottom,
                    ))
                StressCurveShape(series: series, filled: false)
                    .stroke(ramp, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                StressHighDotsShape(series: series)
                    .fill(dotTint)
            }
            if hasMarks {
                StressMovingMarksShape(series: series)
                    .fill(StrandPalette.textSecondary.opacity(0.45))
                    .frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StressTimeAxis: View {
    let series: [StressPoint]

    var body: some View {
        let ticks = StressTrace.timeTicks(series)
        // One instant pinned to the left edge reads as a stray rather than an axis, so it waits for a
        // span to label.
        if ticks.count >= 2 {
            HStack {
                ForEach(Array(ticks.enumerated()), id: \.offset) { i, ts in
                    Text(Date(timeIntervalSince1970: TimeInterval(ts)),
                         format: .dateTime.hour().minute())
                        .font(StrandFont.rounded(9, weight: .semibold))
                        .foregroundStyle(StrandPalette.textSecondary)
                    if i < ticks.count - 1 { Spacer(minLength: 0) }
                }
            }
        }
    }
}

struct StressWidget: Widget {
    static let kind = "StressWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StressProvider()) { entry in
            StressWidgetView(entry: entry)
        }
        .configurationDisplayName("Stress")
        .description("Today's stress as an hour-by-hour curve.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}
