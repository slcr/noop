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
    @Environment(\.colorScheme) private var scheme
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

    private var level: (ramp: ScoreRamp, name: String) {
        switch latest ?? 0 {
        case ..<1: return (calm, String(localized: "LOW"))
        case ..<StressTrace.highBandFloor: return (steady, String(localized: "MEDIUM"))
        default: return (tense, String(localized: "HIGH"))
        }
    }

    private var readout: some View {
        RingReadout(symbol: "brain.head.profile", fraction: latest.map { $0 / StressTrace.domainMax },
                    ramp: level.ramp, headline: String(localized: "Stress"), caption: latest.map { "\(level.name.localizedCapitalized) · \(StressTrace.formatLevel($0))" })
            .frame(width: 112)
    }

    private var curve: some View {
        VStack(spacing: 8) {
            if stats != nil {
                StressCurveChart(series: series, peak: stats?.peak,
                                 bands: [calm, steady, tense].map { $0.mark(scheme) })
                WidgetTimeSpan(ticks: StressTrace.timeTicks(series))
            } else {
                Text("No stress reading yet today")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .font(StrandFont.rounded(11, weight: .medium))
        .foregroundStyle(StrandPalette.textSecondary)
        .padding(.bottom, 4)
    }

    var body: some View {
        HStack(spacing: 20) {
            readout
            curve
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .widgetCanvas { WidgetSurface(ramp: level.ramp) }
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

/// The chart: fill, stroke, and the movement strip beneath them.
///
/// The marks get their OWN row rather than a reserved band inside the chart's coordinate space:
/// a `VStack` gives each part its own rect and the arithmetic
/// disappears.
private struct StressCurveChart: View {
    let series: [StressPoint]
    let peak: StressPoint?
    /// Calm, steady and tense. The curve takes each colour at that level's height.
    let bands: [Color]

    private func shade(_ strength: Double) -> LinearGradient {
        LinearGradient(stops: [.init(color: bands[0].opacity(strength), location: 0.15),
                               .init(color: bands[1].opacity(strength), location: 0.48),
                               .init(color: bands[2].opacity(strength), location: 0.80)],
                       startPoint: .bottom, endPoint: .top)
    }

    private var hasMarks: Bool { series.contains(where: \.moving) }

    /// Where calm ends and where tense begins.
    private var levelLines: some View {
        GeometryReader { geo in
            ForEach([1, StressTrace.highBandFloor], id: \.self) { level in
                Rectangle().fill(StrandPalette.textPrimary.opacity(0.10))
                    .frame(height: 0.5)
                    .offset(y: geo.size.height * (1 - level / StressTrace.domainMax))
            }
        }
    }

    /// The day's highest hour, named. A lone hour is already a dot.
    private var peakMark: some View {
        GeometryReader { geo in
            let points = StressTrace.segments(series, width: geo.size.width, height: geo.size.height).flatMap { $0 }
            if let level = peak?.level, points.count > 1, let top = points.min(by: { $0.y < $1.y }) {
                ChartMark(point: CGPoint(x: top.x, y: top.y), text: StressTrace.formatLevel(level),
                          color: bands[level < 1 ? 0 : level < StressTrace.highBandFloor ? 1 : 2], width: geo.size.width)
            }
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                StressCurveShape(series: series, filled: true)
                    .fill(shade(0.30))
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                StressCurveShape(series: series, filled: false)
                    .stroke(shade(1), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .widgetAccentable()
            .background { levelLines }
            .overlay { peakMark }
            .padding(.top, 8)
            if hasMarks {
                StressMovingMarksShape(series: series)
                    .fill(StrandPalette.textSecondary.opacity(0.3))
                    .frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
