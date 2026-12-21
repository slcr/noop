import SwiftUI

/// The dashboard and Orbit share a single OKLCH conversion. Each hue has a darker
/// text colour and a brighter stroke colour so labels stay readable on white.
private struct MetricInk {
    let primary, secondary, icon, paper, shadow: Color
    let green, blue, orange, teal, purple, rose, lime: Color
    let greenText, blueText, orangeText: Color
    static let light = MetricInk(dark: false)
    static let dark = MetricInk(dark: true)
    static let rim = Color.oklch(1, 0, 0)

    private init(dark: Bool) {
        primary = .oklch(dark ? 0.97 : 0.25, 0.010, 268)
        secondary = .oklch(dark ? 0.78 : 0.55, 0.014, 268)
        icon = .oklch(dark ? 0.67 : 0.73, 0.010, 268)
        paper = dark ? .oklch(0.285, 0.047, 268) : .oklch(1, 0, 0)
        shadow = .oklch(dark ? 0.08 : 0.30, 0.045, 268).opacity(dark ? 0.2 : 0.085)
        green = .oklch(dark ? 0.80 : 0.735, 0.151, 155)
        blue = .oklch(dark ? 0.77 : 0.671, 0.171, 258)
        orange = .oklch(dark ? 0.79 : 0.722, 0.182, 46)
        teal = .oklch(dark ? 0.81 : 0.71, 0.128, 178)
        purple = .oklch(dark ? 0.78 : 0.65, 0.176, 287)
        rose = .oklch(dark ? 0.75 : 0.66, 0.217, 12)
        lime = .oklch(dark ? 0.82 : 0.72, 0.20, 140)
        greenText = dark ? green : .oklch(0.515, 0.124, 155)
        blueText = dark ? blue : .oklch(0.53, 0.173, 258)
        orangeText = dark ? orange : .oklch(0.528, 0.150, 46)
    }
}

/// Direction relative to a reference interval. Higher and lower are directional,
/// since the same direction can mean different things for different metrics.
enum DashboardRange {
    case below, within, above

    init?(value: Double?, range: ClosedRange<Double>?) {
        guard let value, value.isFinite, let range else { return nil }
        self = value < range.lowerBound ? .below : value > range.upperBound ? .above : .within
    }

    fileprivate func color(_ ink: MetricInk, text: Bool = false) -> Color {
        switch self {
        case .below: text ? ink.orangeText : ink.orange
        case .within: text ? ink.greenText : ink.green
        case .above: text ? ink.blueText : ink.blue
        }
    }

    var symbol: String {
        switch self {
        case .below: "arrow.down.circle.fill"
        case .within: "checkmark.circle.fill"
        case .above: "arrow.up.circle.fill"
        }
    }

    /// The middle half of the rail represents the entire reference interval.
    static func position(_ value: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return range.contains(value) ? 0.5 : value < range.lowerBound ? 0 : 1 }
        return min(1, max(0, 0.25 + 0.5 * (value - range.lowerBound) / span))
    }
}

/// The one end-of-series marker every dashboard chart draws, so rails, trends,
/// the stress scale and the heart-rate trace all end in the same dot.
public enum DashboardMarker {
    /// How far the marker, its white rim and its glow reach from its centre.
    /// Plots inset their last point by this much so the canvas never clips it.
    public static let reach: CGFloat = 10

    public static func draw(_ context: inout GraphicsContext, at point: CGPoint, tint: Color) {
        let circle = Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: tint.opacity(0.75), radius: 4))
            layer.fill(circle, with: .color(tint))
        }
        context.stroke(circle, with: .color(MetricInk.rim), lineWidth: 2)
    }
}

private func dashboardDot(_ context: inout GraphicsContext, at point: CGPoint, tint: Color) {
    DashboardMarker.draw(&context, at: point, tint: tint)
}

/// The position is measured against the same interval as the caption. Only
/// the marker and the active segment change colour when a value leaves it.
private struct VitalRail: View {
    let value: Double?
    let range: ClosedRange<Double>?
    let ink: MetricInk

    var body: some View {
        Canvas { context, size in
            let x = size.width / 2
            let length = size.height - 20
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: x),
                         with: .color(ink.secondary.opacity(0.085)))
            guard let state = DashboardRange(value: value, range: range), let value, let range else {
                context.fill(Path(roundedRect: CGRect(x: x - 4, y: 10, width: 8, height: length), cornerRadius: 4),
                             with: .color(ink.secondary.opacity(0.13)))
                return
            }
            let tint = state.color(ink)
            let stops: [CGFloat] = [0, 0.25, 0.75, 1]
            for (i, section) in [DashboardRange.below, .within, .above].enumerated() {
                let active = section == state
                let color = active ? tint : section == .within ? ink.green : ink.secondary
                let height = length * (stops[i+1] - stops[i]) - 2
                let rect = CGRect(x: x - 4, y: size.height - 9 - length * stops[i+1], width: 8, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 4),
                             with: .color(color.opacity(active ? 0.83 : 0.22)))
            }
            let position = DashboardRange.position(value, in: range)
            dashboardDot(&context, at: CGPoint(x: x, y: size.height - 10 - length * position), tint: tint)
        }
        .frame(width: 24, height: 82)
        .accessibilityHidden(true)
    }
}

/// One slot per calendar day. The plot follows the observed values only, so a
/// broad reference interval cannot flatten the line. Gaps stay empty.
private struct DashboardTrend: View {
    let samples: [Double?]
    let tint: Color
    let bars: Bool

    var body: some View {
        Canvas { context, size in
            let values = samples.compactMap { $0 }.filter(\.isFinite)
            guard let peak = values.max(), let low = values.min() else { return }
            if bars {
                let step = size.width / CGFloat(samples.count)
                let width = min(14, step * 0.72)
                for (i, sample) in samples.enumerated() {
                    guard let sample, sample.isFinite else { continue }
                    let height = max(2, size.height * sample / max(1, peak))
                    let rect = CGRect(x: (CGFloat(i) + 0.5) * step - width / 2,
                                      y: size.height - height, width: width, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: min(3, width / 2)),
                                 with: .color(tint.opacity(i == samples.count - 1 ? 1 : 0.52)))
                }
                return
            }
            let inset = DashboardMarker.reach
            let step = (size.width - 2 * inset) / CGFloat(max(1, samples.count - 1))
            var path = Path()
            var connected = false
            for (i, sample) in samples.enumerated() {
                guard let sample, sample.isFinite else { connected = false; continue }
                let y = peak > low ? inset + (size.height - 2 * inset) * (peak - sample) / (peak - low) : size.height / 2
                let point = CGPoint(x: inset + CGFloat(i) * step, y: y)
                if connected { path.addLine(to: point) } else { path.move(to: point) }
                connected = true
                context.fill(Path(ellipseIn: CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)),
                             with: .color(tint))
            }
            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if connected, let point = path.currentPoint { dashboardDot(&context, at: point, tint: tint) }
        }
        .accessibilityHidden(true)
    }
}

public struct DashboardMetricCard: View {
    public enum Style {
        case monitor, trend, stress
        case steps, calories, weight, recovery, effort, rest
    }

    private let style: Style
    private let title: String
    private let symbol: String
    private let number: String?
    private let unit: String
    private let status: String?
    private let date: String?
    private let value: Double?
    private let range: ClosedRange<Double>?
    private let samples: [Double?]
    private let surfaceOpacity: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var numberSize: CGFloat = 24

    public init(style: Style, title: String, symbol: String, number: String?, unit: String = "",
                status: String? = nil, date: String? = nil, value: Double? = nil,
                range: ClosedRange<Double>? = nil, samples: [Double?] = [], surfaceOpacity: Double = 1) {
        self.style = style
        self.title = title
        self.symbol = symbol
        self.number = number
        self.unit = unit
        self.status = status
        self.date = date
        self.value = value
        self.range = range
        self.samples = samples
        self.surfaceOpacity = surfaceOpacity
    }

    private var ink: MetricInk { scheme == .dark ? .dark : .light }
    private var state: DashboardRange? { DashboardRange(value: value, range: range) }
    private var wide: Bool { style == .trend || style == .stress }
    private var hasTrend: Bool { samples.compactMap { $0 }.count >= (style == .steps ? 1 : 2) }

    private var tint: Color {
        switch style {
        case .steps: ink.teal
        case .calories, .effort: ink.orange
        case .weight, .rest: ink.purple
        case .recovery:
            switch ScoreRamp.chargeBand(value) {
            case .low: ink.rose
            case .moderate: ink.orange
            case .good: ink.lime
            case .high: ink.green
            }
        case .trend, .monitor: state?.color(ink) ?? ink.icon
        case .stress: ink.primary
        }
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(ink.icon).accessibilityHidden(true)
            if style == .weight, hasTrend, let status {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NoopMetrics.space1) {
                        Text(title).fixedSize()
                        Spacer(minLength: 0)
                        Text(status).font(StrandFont.caption).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                        Text(status).font(StrandFont.caption)
                    }
                }
                .foregroundStyle(ink.secondary)
            } else {
                Text(title).foregroundStyle(ink.secondary).minimumScaleFactor(0.76)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : style == .monitor ? 1 : 2)
            }
            if wide {
                Spacer(minLength: 4)
                Image(systemName: "arrow.right").font(StrandFont.glyph(13, weight: .semibold))
                    .foregroundStyle(ink.secondary).accessibilityHidden(true)
            }
        }
        .font(StrandFont.rounded(labelSize - (wide ? 1 : 0), weight: .semibold))
    }

    private var measurement: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
            Text(number ?? "—")
                .font(StrandFont.number(numberSize + (wide ? 3 : 0)))
                .foregroundStyle(number == nil ? ink.icon : ink.primary)
            if number != nil && !unit.isEmpty {
                Text(unit).font(StrandFont.rounded(labelSize + (wide ? 2 : -1), weight: .semibold))
                    .foregroundStyle(ink.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.74)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var caption: some View {
        if let status, !(style == .weight && hasTrend) {
            HStack(spacing: 6) {
                if let state {
                    Image(systemName: state.symbol).font(StrandFont.glyph(labelSize - 3))
                        .foregroundStyle(tint).accessibilityHidden(true)
                }
                let size = labelSize - (wide ? 1 : 0)
                ViewThatFits(in: .horizontal) {
                    Text(status).font(StrandFont.rounded(size, weight: .semibold)).fixedSize()
                    Text(status).font(StrandFont.rounded(size * 0.84, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(state?.color(ink, text: true) ?? ink.secondary)
            }
            .lineLimit(nil)
        }
        if let date { Text(date).font(StrandFont.caption).foregroundStyle(ink.secondary) }
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !wide { heading }
            if style == .monitor && number == nil, let status {
                Text(status).font(StrandFont.rounded(numberSize - 3, weight: .semibold))
                    .foregroundStyle(ink.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                measurement
                caption
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var plot: some View {
        if style == .stress, let value {
            Canvas { context, size in
                let inset = DashboardMarker.reach
                let length = size.width - 2 * inset
                let zones = [ink.blue, ink.green, ink.orange]
                for (i, color) in zones.enumerated() {
                    let rect = CGRect(x: inset + CGFloat(i) * length / 3 + 1, y: size.height / 2 - 4,
                                      width: max(0, length / 3 - 2), height: 8)
                    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(color.opacity(0.82)))
                }
                let position = min(1, max(0, value / 3))
                dashboardDot(&context, at: CGPoint(x: inset + position * length, y: size.height / 2),
                             tint: zones[value < 1 ? 0 : value < 2 ? 1 : 2])
            }
            .frame(height: 24)
            .accessibilityHidden(true)
        } else if hasTrend {
            // Weigh-ins can start late in the selected window. Keep gaps between
            // observations while letting the recorded part use the full width.
            let series = style == .weight ? Array(samples.drop(while: { $0 == nil })) : samples
            DashboardTrend(samples: series, tint: tint, bars: style == .steps)
                .frame(height: wide ? 60 : 30)
        } else if style == .trend {
            VitalRail(value: value, range: range, ink: ink)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            if wide { heading }
            if wide && typeSize.isAccessibilitySize {
                readout
                if hasTrend || style == .stress { plot }
            } else {
                HStack(spacing: NoopMetrics.space2) {
                    readout
                    if style == .monitor {
                        VitalRail(value: value, range: range, ink: ink)
                    } else if wide {
                        plot.frame(maxWidth: hasTrend || style == .stress ? 180 : 24)
                    }
                }
            }
            if !wide && hasTrend { plot }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 106, maxHeight: wide ? nil : .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: NoopVisualStyle.cardRadius, style: .continuous)
                .fill(ink.paper.opacity(surfaceOpacity))
                .shadow(color: ink.shadow, radius: 10, y: 3)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
