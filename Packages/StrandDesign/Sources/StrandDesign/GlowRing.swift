import SwiftUI

// MARK: - GlowRing — crisp WHOOP-style score ring
//
// Quality here is CRISPNESS, not blur. A clean solid arc with rounded caps over a clearly-visible
// full-circle track (so the ring reads as "X% of a circle"), a bold centred number that counts up, and
// only a TIGHT, low-opacity glow hugging the arc (additive on dark, hidden on light) — never a wide
// fuzzy bloom. The arc springs in from 12 o'clock and re-animates when the value changes (day nav).
// Theme-aware (number + track follow light/dark). Motion gated on Reduce Motion; macOS-13 / iOS-17 safe.

public struct GlowRing: View {

    /// Target fill, 0...1.
    public var fraction: Double
    /// The number shown in the centre — rolls up to this.
    public var value: Double
    /// Formats the (animated) value into the centre string.
    public var format: (Double) -> String
    /// The arc colour (solid, saturated — the domain accent).
    public var color: Color
    public var diameter: CGFloat
    public var lineWidth: CGFloat

    public init(fraction: Double, value: Double, format: @escaping (Double) -> String,
                color: Color, diameter: CGFloat, lineWidth: CGFloat) {
        self.fraction = fraction
        self.value = value
        self.format = format
        self.color = color
        self.diameter = diameter
        self.lineWidth = lineWidth
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    /// The centre-number font for a ring of the given diameter — the house numeral at `diameter * 0.36`,
    /// bold. Exposed so an EMPTY / carried / "No data" ring (which doesn't draw a `GlowRing`) can render
    /// its centre text in the EXACT same size + weight as a filled ring, keeping the hero trio's three
    /// centre read-outs visually consistent regardless of state.
    public static func centerFont(diameter: CGFloat) -> Font {
        StrandFont.rounded(diameter * 0.36, weight: .bold)
    }

    private var clamped: CGFloat { CGFloat(min(max(fraction, 0), 1)) }
    private var filled: CGFloat { appeared ? clamped : 0 }
    private var shown: Double { appeared ? value : 0 }
    private var drawSpring: Animation { .spring(response: 0.9, dampingFraction: 0.86) }

    public var body: some View {
        ZStack {
            // Clearly-visible full-circle track, so the arc reads as a fraction of a circle (like WHOOP).
            Circle()
                .stroke(StrandPalette.textPrimary.opacity(0.10),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            // Design Reset: NO glow. A flat, crisp solid arc only — the clean Material-style look.
            arc.stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            // Centred rolling number.
            Text(format(shown))
                .font(Self.centerFont(diameter: diameter))
                .foregroundStyle(StrandPalette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .padding(.horizontal, lineWidth + 4)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.85), value: shown)
        }
        .frame(width: diameter, height: diameter)
        .animation(reduceMotion ? nil : drawSpring, value: filled)
        .onAppear { appeared = true }
    }

    /// The trimmed arc, drawn from 12 o'clock clockwise.
    private var arc: some Shape {
        Circle().trim(from: 0, to: max(0.0001, filled)).rotation(.degrees(-90))
    }
}

/// The same track and rounded progress stroke at both dashboard sizes.
/// An empty reading has no arc. The enclosing row owns taps and accessibility.
public struct MetricRing: View {
    private let fraction: Double?
    private let ramp: ScoreRamp
    private let stroke: CGFloat
    private let track: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(fraction: Double?, ramp: ScoreRamp, stroke: CGFloat = 3.5,
                track: Color = StrandPalette.textPrimary.opacity(0.08)) {
        self.fraction = fraction
        self.ramp = ramp
        self.stroke = stroke
        self.track = track
    }

    public var body: some View {
        ZStack {
            Circle().strokeBorder(track, lineWidth: stroke)
                .shadow(color: NoopVisualStyle.shadow.opacity(0.12), radius: 2, y: 1)
            if let fraction, fraction > 0 {
                let progress = min(1, fraction)
                let gradient = AngularGradient(colors: ramp.colors, center: .center,
                                               startAngle: .zero, endAngle: .degrees(progress * 360))
                Circle().inset(by: stroke / 2)
                    .trim(from: 0, to: progress)
                    .stroke(gradient, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: ramp.tip.opacity(0.26), radius: stroke * 0.42, y: 1)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fraction)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A score ring shared by the daily overview and the night report.
/// Callers format the number in the selected units. Missing readings leave the track empty.
public struct ScoreRing: View {
    private let value: String
    private let fraction: Double?
    private let ramp: ScoreRamp
    private let showsPercent: Bool
    private let prominent: Bool
    private let floating: Bool
    private let caption: String?
    private let targetBand: ClosedRange<Double>?
    private let ink: Color

    /// `floating` draws the open, card-less hero style: a larger ring around a raised disc that carries
    /// the number, so the ring can sit straight on the scene without a panel behind it. A floating,
    /// prominent ring tints its number with the ramp and can carry a `caption` under it.
    /// `targetBand` (fractions of the ring, floating only) marks a goal range as a striped arc in the groove.
    public init(value: String, fraction: Double?, ramp: ScoreRamp, showsPercent: Bool = true,
                prominent: Bool = false, floating: Bool = false, caption: String? = nil,
                targetBand: ClosedRange<Double>? = nil, ink: Color = StrandPalette.textPrimary) {
        self.value = value
        self.fraction = fraction
        self.ramp = ramp
        self.showsPercent = showsPercent
        self.prominent = prominent
        self.floating = floating
        self.caption = caption
        self.targetBand = targetBand
        self.ink = ink
    }

    public var body: some View {
        if floating { floatingBody } else { standardBody }
    }

    private var floatingBody: some View {
        // `prominent` scales the same plate up for a detail screen's hero.
        let stroke = prominent ? 10 : NoopVisualStyle.floatingScoreStroke
        let rim = prominent ? 10 : NoopMetrics.space2
        // On a detail hero the number takes the score's colour, darkened so it holds on white.
        let tinted = prominent && fraction != nil
        return ZStack {
            // Raised outer plate with a hairline that darkens toward the bottom edge, as if lit from
            // above. Over a detail photo it is frosted, so the scene still reads through the rim.
            Group {
                if prominent {
                    Circle().fill(.ultraThinMaterial)
                        .overlay(Circle().fill(NoopVisualStyle.surface.opacity(0.45)))
                } else {
                    Circle().fill(NoopVisualStyle.surface)
                }
            }
                .overlay(Circle().strokeBorder(
                    LinearGradient(colors: [ink.opacity(0.04), ink.opacity(0.16)],
                                   startPoint: .topTrailing, endPoint: .bottomLeading),
                    lineWidth: NoopMetrics.hairlineWidth))
                .shadow(color: NoopVisualStyle.shadow.opacity(0.10), radius: 10, y: 4)
            // Recessed groove the progress arc runs in: darker toward the top, where the plate's
            // edge would shade it.
            Circle()
                .strokeBorder(
                    LinearGradient(colors: [ink.opacity(0.13), ink.opacity(0.07)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: stroke)
                .padding(rim)
            if let band = targetBand {
                let lo = max(0, min(1, band.lowerBound)), hi = max(0, min(1, band.upperBound))
                Circle().inset(by: stroke / 2)
                    .trim(from: lo, to: hi)
                    .stroke(ramp.tip.opacity(0.45),
                            style: StrokeStyle(lineWidth: stroke, dash: [1.5, 2.5]))
                    .rotationEffect(.degrees(-90))
                    .padding(rim)
                    .accessibilityHidden(true)
            }
            MetricRing(fraction: fraction, ramp: ramp, stroke: stroke, track: .clear)
                .padding(rim)
            // Inner disc sits a touch above the groove, with its own lit hairline.
            Circle()
                .fill(NoopVisualStyle.surface)
                .overlay(Circle().strokeBorder(
                    LinearGradient(colors: [ink.opacity(0.10), ink.opacity(0.02)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: NoopMetrics.hairlineWidth))
                .shadow(color: NoopVisualStyle.shadow.opacity(0.12), radius: 3, y: 1.5)
                .padding(rim + stroke)
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: prominent ? 2 : 3) {
                    Text(value).font(StrandFont.number(prominent ? 40 : 21, weight: prominent ? .bold : .semibold))
                    if fraction != nil && showsPercent {
                        Text("%").font(prominent ? StrandFont.title2 : StrandFont.caption.weight(.semibold))
                    }
                }
                .foregroundStyle(tinted ? ramp.tip : ink)
                .brightness(tinted ? -0.14 : 0)
                if prominent, let caption {
                    Text(caption)
                        .font(StrandFont.subhead.weight(.medium))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, rim + stroke + NoopMetrics.space2)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: prominent ? NoopVisualStyle.floatingScoreDiameterProminent
                                   : NoopVisualStyle.floatingScoreDiameter)
    }

    private var standardBody: some View {
        let stroke = prominent ? 14 : NoopVisualStyle.scoreStroke
        return ZStack {
            MetricRing(fraction: fraction, ramp: ramp, stroke: stroke,
                       track: ink.opacity(prominent ? 0.15 : 0.06))
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(value).font(StrandFont.number(prominent ? 44 : 23, weight: .bold))
                if fraction != nil && showsPercent {
                    Text("%").font(prominent ? StrandFont.title2 : StrandFont.caption.weight(.semibold))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, stroke + NoopMetrics.space1)
            .foregroundStyle(ink)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: prominent ? 156 : NoopVisualStyle.scoreDiameter)
    }
}
