import SwiftUI
import StrandDesign
import WidgetKit

// What makes a widget look like the app without competing with the Home Screen around it: the app's card
// surface with its slight grain, a soft wash in the widget's own ramp, and the raised score rings. On a
// tinted or clear Home Screen the system drops the surface and keeps only opacity.

/// The app's card surface washed in the widget's own ramp: its deep end behind the main reading, its light
/// end in the opposite corner.
struct WidgetSurface: View {
    var ramp: ScoreRamp?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            StrandPalette.surfaceRaised
            if let ramp {
                GeometryReader { geo in
                    let reach = max(geo.size.width, geo.size.height)
                    glow(ramp.mark(scheme), scheme == .dark ? 0.22 : 0.15, .topLeading, reach * 0.95)
                    glow(ramp.colors[0], scheme == .dark ? 0.09 : 0.17, .bottomTrailing, reach * 0.8)
                }
            }
            AtmosphericGrainOverlay(fadesBottom: false)
        }
    }

    private func glow(_ color: Color, _ strength: Double, _ corner: UnitPoint, _ radius: CGFloat) -> some View {
        RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: corner,
                       startRadius: 0, endRadius: radius)
    }
}

extension ScoreRamp {
    /// The single colour a widget draws its marks in: the ramp's tip, or its brighter middle step where a
    /// deep tip would sink into the dark surface.
    func mark(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? colors[colors.count / 2] : tip
    }
}

/// The Today score ring, flat where the system would turn its plate into a white disc.
struct WidgetRing: View {
    let value: String
    let fraction: Double?
    let ramp: ScoreRamp
    /// Stands in for the number where the headline under the ring already gives it.
    var symbol: String?
    /// Set for a small ring: the plate is drawn at Today's size and scaled, so its proportions hold.
    var diameter: CGFloat?
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder private var ring: some View {
        ScoreRing(value: value, fraction: fraction, ramp: ramp, showsPercent: false,
                  floating: mode == .fullColor)
            .widgetAccentable()
            .overlay {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(ramp.mark(scheme))
                        .accessibilityHidden(true)
                }
            }
    }

    var body: some View {
        if let diameter {
            let full = NoopVisualStyle.floatingScoreDiameter
            ring.frame(width: full, height: full)
                .scaleEffect(diameter / full)
                .frame(width: diameter, height: diameter)
        } else {
            ring
        }
    }
}

/// An icon on the same raised plate as the score rings.
struct WidgetDisc: View {
    let symbol: String
    let tint: Color
    let diameter: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let full = mode == .fullColor
        Image(systemName: symbol)
            .font(.system(size: diameter * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .widgetAccentable()
            .frame(width: diameter, height: diameter)
            .background {
                Circle().fill(NoopVisualStyle.surface.opacity(full ? 1 : 0.12))
                    .overlay(Circle().strokeBorder(
                        LinearGradient(colors: [StrandPalette.textPrimary.opacity(0.04), StrandPalette.textPrimary.opacity(0.16)],
                                       startPoint: .topTrailing, endPoint: .bottomLeading),
                        lineWidth: NoopMetrics.hairlineWidth))
                    .shadow(color: NoopVisualStyle.shadow.opacity(full ? 0.12 : 0), radius: diameter / 9, y: diameter / 24)
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Fills the widget edge to edge; the widget must disable its content margins.
    func widgetCanvas<B: View>(@ViewBuilder _ background: () -> B) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
            .containerBackground(for: .widget, content: background)
    }
}

/// Seven days as upright bars with the target as a dashed line across them. Today is at full strength, the
/// rest recede.
struct WeekRails: View {
    /// Oldest first, today last. nil is a day without a reading.
    let values: [Int?]
    let target: Int?
    let ramp: ScoreRamp
    let endingOn: Date
    @Environment(\.colorScheme) private var scheme

    private func letter(_ index: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: index - 6, to: endingOn) ?? endingOn
        return calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }

    private var fill: LinearGradient {
        LinearGradient(colors: scheme == .dark ? [ramp.colors[0], ramp.mark(scheme)] : [ramp.colors[ramp.colors.count / 2], ramp.tip],
                       startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        // The tallest day or the target reaches the top, so a day over the target shows how far over.
        let top = Double(max(1, target ?? 1, values.compactMap { $0 }.max() ?? 1))
        VStack(spacing: 4) {
            GeometryReader { geo in
                let slot = geo.size.width / CGFloat(max(1, values.count))
                let width = min(16, slot - 6)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(values.indices, id: \.self) { index in
                        Capsule()
                            .fill(values[index] == nil ? AnyShapeStyle(StrandPalette.textPrimary.opacity(0.10)) : AnyShapeStyle(fill))
                            .opacity(index == 6 || values[index] == nil ? 1 : 0.45)
                            .frame(width: width, height: max(width, geo.size.height * Double(values[index] ?? 0) / top))
                            .widgetAccentable()
                            .frame(width: slot, height: geo.size.height, alignment: .bottom)
                    }
                }
                if let target {
                    WidgetTargetLine()
                        .frame(height: 1)
                        .offset(y: min(geo.size.height - 1, geo.size.height * (1 - Double(target) / top)))
                }
            }
            HStack(spacing: 0) {
                ForEach(values.indices, id: \.self) { index in
                    Text(verbatim: letter(index))
                        .font(StrandFont.rounded(10, weight: index == 6 ? .heavy : .semibold))
                        .foregroundStyle(index == 6 ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The dashed line that marks a target, in a chart and in the caption naming it.
struct WidgetTargetLine: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
            }
            .stroke(StrandPalette.textPrimary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }
}

/// Names the week's average and what the dashed line stands for.
struct WeekCaption: View {
    let average: String?
    let target: String?

    var body: some View {
        HStack(spacing: 5) {
            if let average { Text("Average \(average)") }
            Spacer(minLength: 4)
            if let target {
                WidgetTargetLine().frame(width: 14, height: 8).accessibilityHidden(true)
                Text(verbatim: target)
            }
        }
        .font(StrandFont.rounded(11, weight: .medium))
        .foregroundStyle(StrandPalette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// A point worth naming on a chart, with its value just above or below it.
struct ChartMark: View {
    let point: CGPoint
    let text: String?
    let color: Color
    var above = true
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(color)
                .frame(width: 7, height: 7)
                .background(Circle().fill(StrandPalette.surfaceRaised).padding(-2))
                .position(point)
                .widgetAccentable()
            if let text {
                Text(verbatim: text)
                    .font(StrandFont.rounded(11, weight: .bold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize()
                    .position(x: min(max(point.x, 10), max(10, width - 10)), y: point.y + (above ? -13 : 13))
            }
        }
    }
}

/// When a chart starts and ends.
struct WidgetTimeSpan: View {
    let ticks: [Int64]

    var body: some View {
        // One instant pinned to the left edge reads as a stray, so it waits for a span to label.
        if ticks.count >= 2, let first = ticks.first, let last = ticks.last {
            HStack {
                label(first)
                Spacer(minLength: 4)
                label(last)
            }
            .font(StrandFont.rounded(11, weight: .medium))
            .foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func label(_ ts: Int64) -> Text {
        Text(Date(timeIntervalSince1970: TimeInterval(ts)), format: .dateTime.hour().minute())
    }
}
