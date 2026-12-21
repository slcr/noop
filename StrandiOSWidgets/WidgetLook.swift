import SwiftUI
import StrandDesign
import WidgetKit

// What makes a widget look like the app: Today's sky or one of the score scenes behind it, raised score
// rings, and frosted panels. On a tinted or clear Home Screen the system keeps only opacity, so plates and
// panels fade back there and the content stays readable.

/// Today's sky at the entry's hour.
struct WidgetSky: View {
    let date: Date

    var body: some View {
        let clock = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = Double(clock.hour ?? 12) + Double(clock.minute ?? 0) / 60
        ZStack {
            StrandPalette.surfaceBase
            // Twice as tall as the widget, so the wash is still strong at the lower edge.
            GeometryReader { geo in
                OrbitSky(hour: hour, ready: false)
                    .frame(width: geo.size.width, height: geo.size.height * 1.7)
            }
            AtmosphericGrainOverlay(fadesBottom: false)
        }
    }
}

/// A score scene.
struct WidgetScene: View {
    let name: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color.clear
            .overlay { Image(name).resizable().aspectRatio(contentMode: .fill) }
            .clipped()
            // The headline sits on the busiest part of the night scenes, so they deepen toward the foot.
            .overlay(LinearGradient(colors: [.clear, .black.opacity(scheme == .dark ? 0.6 : 0)],
                                    startPoint: .center, endPoint: .bottom))
            .overlay(AtmosphericGrainOverlay(fadesBottom: false))
    }
}

/// The Today score ring, flat where the system would turn its plate into a white disc.
struct WidgetRing: View {
    let value: String
    let fraction: Double?
    let ramp: ScoreRamp
    var showsPercent = true
    /// Set for a small ring: the plate is drawn at Today's size and scaled, so its proportions hold.
    var diameter: CGFloat?
    @Environment(\.widgetRenderingMode) private var mode

    @ViewBuilder private var ring: some View {
        ScoreRing(value: value, fraction: fraction, ramp: ramp, showsPercent: showsPercent,
                  floating: mode == .fullColor)
            .widgetAccentable()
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
            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.65), tint], startPoint: .topLeading,
                                            endPoint: .bottomTrailing))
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

private struct WidgetPanel: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content.background {
            shape.fill(NoopVisualStyle.surface.opacity(mode == .fullColor ? 0.76 : 0.12))
                .overlay(shape.strokeBorder(Color.white.opacity(mode == .fullColor ? 0.18 : 0), lineWidth: 0.5))
        }
    }
}

extension View {
    func widgetPanel() -> some View { modifier(WidgetPanel()) }

    /// Fills the widget edge to edge; the widget must disable its content margins.
    func widgetCanvas<B: View>(@ViewBuilder _ background: () -> B) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
            .containerBackground(for: .widget, content: background)
    }
}

/// Seven days as upright rails that fill toward the target. A day that reached it is full and glows.
struct WeekRails: View {
    /// Oldest first, today last. nil is a day without a reading.
    let values: [Int?]
    let target: Int
    let ramp: ScoreRamp
    let endingOn: Date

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
                        let width = min(18, geo.size.width - 6)
                        ZStack(alignment: .bottom) {
                            Capsule().fill(StrandPalette.textPrimary.opacity(0.08))
                            if let share {
                                Capsule()
                                    .fill(LinearGradient(colors: ramp.colors.reversed(), startPoint: .bottom, endPoint: .top))
                                    .frame(height: max(width, geo.size.height * share))
                                    .shadow(color: ramp.tip.opacity(share >= 1 ? 0.55 : 0), radius: 4)
                            }
                            if let share, share >= 1 {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .frame(width: width, height: width)
                                    .frame(maxHeight: .infinity, alignment: .top)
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
