import StrandDesign
import SwiftUI
import WidgetKit

/// Home-screen widget: the live heart rate with the last `HrTrace.windowSec` drawn as a trace (#1957).
///
/// The trace is a stroked `Path`, resolution-independent. What is shared with the app is `HrTrace` — the retention rule, the normalisation and the tick choices — because those are the same
/// reading of the same heart.
///
/// Honest-blank throughout: no reading shows an em dash and no chart, never a flat
/// line at zero. A single point draws a dot, because a widget added this minute has exactly one.
struct HeartRateEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct HeartRateProvider: TimelineProvider {
    func placeholder(in context: Context) -> HeartRateEntry {
        HeartRateEntry(date: Date(), snap: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (HeartRateEntry) -> Void) {
        completion(HeartRateEntry(date: Date(), snap: WidgetSnapshot.load() ?? (context.isPreview ? .placeholder : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HeartRateEntry>) -> Void) {
        let entry = HeartRateEntry(date: Date(), snap: WidgetSnapshot.load())
        // The app reloads timelines when the heart rate moves, so this is only the safety net for when
        // it is not running. Fifteen minutes rather than the trace's one-minute bucket: a widget cannot
        // outrun its publisher, and asking more often spends budget WidgetKit would decline anyway.
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date())
            ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

/// The trace itself: a stroked path with a fill beneath it.
///
/// Takes its size from the geometry rather than a guess.
private struct HrTraceShape: Shape {
    let series: [HrPoint]
    /// When true, close the path down to the baseline for the gradient fill.
    let filled: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let pts = HrTrace.points(series, width: rect.width, height: rect.height)
        guard let first = pts.first else { return path }
        if pts.count == 1 {
            // One reading is not a line. A dot says "one reading"; an empty box says "no data", and
            // those are different things.
            guard !filled else { return path }
            let r: CGFloat = 2.5
            path.addEllipse(in: CGRect(x: max(first.x, r) - r, y: first.y - r, width: r * 2, height: r * 2))
            return path
        }
        // Draw a run at a time, lifting the pen across the gaps. x is mapped by TIME, so a gap already
        // occupies its true width; it was only the line drawn across it that was never measured.
        for run in HrTrace.runs(pts) {
            let head = pts[run.lowerBound]
            guard run.lowerBound != run.upperBound else {
                // A lone reading between two gaps is not a line either, and gets the same dot the
                // single-point series above does.
                if !filled {
                    // Held a full dot inside the box: the likeliest lone run of all is the NEWEST
                    // reading after a long disconnect, which sits exactly on the right edge.
                    let dot: CGFloat = 2.5
                    let cx = min(max(head.x, dot), max(rect.maxX - dot, dot))
                    path.addEllipse(in: CGRect(x: cx - dot, y: head.y - dot,
                                               width: dot * 2, height: dot * 2))
                }
                continue
            }
            // Each run closes its own area, so the gradient stops at the gap along with the line.
            if filled {
                path.move(to: CGPoint(x: head.x, y: rect.maxY))
                path.addLine(to: CGPoint(x: head.x, y: head.y))
            } else {
                path.move(to: CGPoint(x: head.x, y: head.y))
            }
            for i in (run.lowerBound + 1)...run.upperBound {
                path.addLine(to: CGPoint(x: pts[i].x, y: pts[i].y))
            }
            if filled {
                path.addLine(to: CGPoint(x: pts[run.upperBound].x, y: rect.maxY))
                path.closeSubpath()
            }
        }
        return path
    }
}

struct HeartRateWidgetView: View {
    let entry: HeartRateEntry

    /// Pruned on the way OUT as well as on the way in. A widget rendered hours after the last publish
    /// would otherwise draw a trace whose newest point is long stale, under a time axis implying it is
    /// current — and WidgetKit renders an entry at ITS date, which is why the window is measured from
    /// `entry.date` rather than from `Date()`.
    private var series: [HrPoint] {
        HrTrace.prune(entry.snap?.hrSeries ?? [], nowSec: Int64(entry.date.timeIntervalSince1970))
    }
    private var stats: HrTrace.Stats? { HrTrace.stats(series) }
    /// Age-checked, so an hours-old reading is not printed as current. Without this the prune above made
    /// the card incoherent: the trace emptied while the headline kept its confident number.
    private var shown: (bpm: Int?, stale: Bool) {
        HrDisplay.resolve(bpm: entry.snap?.bpm, newestPointTs: series.last?.ts, now: entry.date)
    }
    /// This widget shows heart rate without assigning a training zone.
    private var ramp: ScoreRamp { .charge(0) }
    private var accent: Color { ramp.tip }

    private var live: Bool { shown.bpm != nil && !shown.stale }

    private var readout: some View {
        VStack(spacing: 4) {
            VStack(spacing: -3) {
                Text(shown.bpm.map(String.init) ?? "—")
                    .font(StrandFont.number(30, weight: .bold))
                if shown.bpm != nil {
                    Text("bpm")
                        .font(StrandFont.rounded(12, weight: .semibold))
                }
            }
            // An old or missing reading pales the heart, where white would not read.
            .foregroundStyle(live ? .white : StrandPalette.textPrimary)
            // The widest part of a heart is above its middle.
            .offset(y: -7)
            .frame(width: 100, height: 92)
            .background { WidgetHeart(live: live) }
            // Only an old reading needs its time; a current one is simply current.
            if shown.stale, let updated = entry.snap?.updated, updated != .distantPast {
                Text("Updated \(updated, format: .dateTime.hour().minute())")
                    .font(StrandFont.rounded(11, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 112)
        .frame(maxHeight: .infinity)
    }

    private var trace: some View {
        VStack(spacing: 6) {
            if series.isEmpty {
                Text("No heart rate in the last three hours")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HrTraceChart(series: series, ramp: ramp)
                WidgetTimeSpan(ticks: HrTrace.timeTicks(series))
            }
        }
        .font(StrandFont.rounded(11, weight: .medium))
        .foregroundStyle(StrandPalette.textSecondary)
        .lineLimit(2)
    }

    var body: some View {
        HStack(spacing: 20) {
            readout
            trace
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .widgetCanvas { WidgetSurface(ramp: ramp) }
    }

    /// One spoken sentence rather than a run of loose numbers. SwiftUI can combine the whole card, so
    /// it does. Staleness is not encoded in colour here at all, so nothing needs saying about it.
    private var accessibilityText: String {
        // String(localized:) rather than bare literals. The audit DOES scan `.accessibilityLabel(`, but
        // it matches a literal sitting immediately after the paren — and this is a computed property, so
        // extracting the sentence here hid it from the check. Hardcoded English would have shipped to
        // every locale with the gate green.
        guard let bpm = shown.bpm else { return String(localized: "Heart rate, no reading") }
        guard let stats else { return String(localized: "Heart rate \(bpm) bpm") }
        return String(localized: "Heart rate \(bpm) bpm, minimum \(stats.min), maximum \(stats.max)")
    }
}

/// The Live screen's heart as a still. Widgets cannot run its shader, so the asset is one frame of it.
private struct WidgetHeart: View {
    let live: Bool
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        image
            // The asset leaves room for the glow and the rings of the last beats.
            .frame(width: 140, height: 140)
            .opacity(live ? (mode == .fullColor ? 1 : 0.5) : 0.35)
            .accessibilityHidden(true)
    }

    /// Desaturated on a tinted Home Screen: as one flat tint the heart would swallow its number.
    @ViewBuilder private var image: some View {
        if #available(iOS 18, *) {
            Image("widgetHeart").resizable().widgetAccentedRenderingMode(.desaturated)
        } else {
            Image("widgetHeart").resizable()
        }
    }
}

/// The trace with its lowest and highest reading named, and a dot on the newest.
private struct HrTraceChart: View {
    let series: [HrPoint]
    let ramp: ScoreRamp

    var body: some View {
        ZStack {
            HrTraceShape(series: series, filled: true)
                .fill(LinearGradient(
                    colors: [ramp.tip.opacity(0.30), ramp.tip.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom,
                ))
            HrTraceShape(series: series, filled: false)
                .stroke(LinearGradient(colors: [ramp.tip, ramp.colors[1]], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .widgetAccentable()
        .overlay {
            GeometryReader { geo in
                let points = HrTrace.points(series, width: geo.size.width, height: geo.size.height)
                    .map { CGPoint(x: $0.x, y: $0.y) }
                if points.count > 1, points.count == series.count, let last = points.last {
                    let low = series.indices.min { series[$0].bpm < series[$1].bpm } ?? 0
                    let high = series.indices.max { series[$0].bpm < series[$1].bpm } ?? 0
                    ChartMark(point: last, text: nil, color: ramp.tip, width: geo.size.width)
                    if series[low].bpm < series[high].bpm {
                        ChartMark(point: points[high], text: "\(series[high].bpm)", color: ramp.tip, width: geo.size.width)
                        ChartMark(point: points[low], text: "\(series[low].bpm)", color: ramp.colors[1], above: false,
                                  width: geo.size.width)
                    }
                }
            }
        }
        .padding(.vertical, 16)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HeartRateWidget: Widget {
    static let kind = "HeartRateWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: HeartRateProvider()) { entry in
            HeartRateWidgetView(entry: entry)
        }
        .configurationDisplayName("Heart Rate")
        .description("Live heart rate with the last three hours as a trace.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}
