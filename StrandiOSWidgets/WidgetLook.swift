import SwiftUI
import StrandDesign
import WidgetKit

// What makes a widget look like the app without competing with the Home Screen around it: the app's card
// surface with its slight grain, a faint glow in the widget's one colour, and the raised score rings. On a
// tinted or clear Home Screen the system drops the surface and keeps only opacity.

/// The app's card surface with a faint glow of the widget's own colour behind the main reading.
struct WidgetSurface: View {
    var tint: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            StrandPalette.surfaceRaised
            if let tint {
                GeometryReader { geo in
                    RadialGradient(colors: [tint.opacity(scheme == .dark ? 0.13 : 0.10), tint.opacity(0)],
                                   center: .topLeading, startRadius: 0,
                                   endRadius: min(geo.size.width, geo.size.height) * 1.3)
                }
            }
            AtmosphericGrainOverlay(fadesBottom: false)
        }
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

/// Seven days as upright bars that fill toward the target. Today is at full strength, the rest recede.
struct WeekRails: View {
    /// Oldest first, today last. nil is a day without a reading.
    let values: [Int?]
    let target: Int
    let ramp: ScoreRamp
    let endingOn: Date
    @Environment(\.colorScheme) private var scheme

    private func letter(_ index: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: index - 6, to: endingOn) ?? endingOn
        return calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(values.indices, id: \.self) { index in
                let share = values[index].map { min(1, Double($0) / Double(max(1, target))) }
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        let width = min(14, geo.size.width - 6)
                        ZStack(alignment: .bottom) {
                            Capsule().fill(StrandPalette.textPrimary.opacity(0.06))
                            if let share {
                                Capsule()
                                    .fill(ramp.mark(scheme).opacity(index == 6 ? 1 : 0.38))
                                    .frame(height: max(width, geo.size.height * share))
                                    .widgetAccentable()
                            }
                        }
                        .frame(width: width)
                        .frame(maxWidth: .infinity)
                    }
                    Text(verbatim: letter(index))
                        .font(StrandFont.rounded(10, weight: index == 6 ? .heavy : .semibold))
                        .foregroundStyle(index == 6 ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                }
            }
        }
        .accessibilityHidden(true)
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
