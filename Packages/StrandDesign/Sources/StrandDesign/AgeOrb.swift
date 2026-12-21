import SwiftUI

/// The Body Age orb: a dark sphere lit from its rim in the age tone, with slow motes drifting round the
/// edge. Content (the number) sits in the middle. The sphere stays dark in both appearances, so content
/// uses the on-dark text colours.
public struct AgeOrb<Content: View>: View {
    private let tone: AgeTone
    @ViewBuilder private let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    public init(tone: AgeTone, @ViewBuilder content: @escaping () -> Content) {
        self.tone = tone; self.content = content
    }

    /// Rim light, bright to deep. Neutral has no hue of its own, so it borrows a cool grey.
    private var rim: [Color] {
        tone == .neutral ? [Color(hex: "#E9EEF5"), Color(hex: "#AEB8C6"), Color(hex: "#7C8595")] : tone.ramp
    }

    public var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            // The sphere leaves room round it for the glow.
            let d = side * 0.84
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [rim[1].opacity(0.42), rim[1].opacity(0.12), .clear],
                                         center: .center, startRadius: d * 0.42, endRadius: side * 0.5))
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: Self.core, location: 0),
                        .init(color: Self.core, location: 0.66),
                        .init(color: rim[2].opacity(0.55), location: 0.9),
                        .init(color: rim[1], location: 1),
                    ], center: .center, startRadius: 0, endRadius: d / 2))
                    .frame(width: d, height: d)
                Group {
                    if motion.poseStill(reduceMotion) {
                        // At rest the motes are drawn once, with no timeline behind them.
                        Canvas { ctx, size in AgeOrbMotes.draw(&ctx, size: size, radius: d / 2, time: 0) }
                    } else {
                        // The motes move a fraction of a point per frame, so 20 fps is plenty.
                        TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
                            Canvas { ctx, size in
                                AgeOrbMotes.draw(&ctx, size: size, radius: d / 2,
                                                 time: timeline.date.timeIntervalSinceReferenceDate)
                            }
                        }
                    }
                }
                .frame(width: d, height: d)
                .clipShape(Circle())
                .accessibilityHidden(true)
                Circle()
                    .strokeBorder(AngularGradient(colors: [rim[0], rim[1], rim[2], rim[1], rim[0]], center: .center),
                                  lineWidth: 1.5)
                    .frame(width: d, height: d)
                content()
                    .frame(width: d * 0.7)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private static var core: Color { Color(hex: "#04070A") }
}

/// The orb's drifting motes. Outside `AgeOrb` because a generic type cannot hold stored statics.
private enum AgeOrbMotes {
    /// One mote: where on the rim band it sits, how big and bright it is, and how fast it moves.
    struct Mote { let angle, band, size, alpha, speed, phase: Double }

    /// A fixed set, so the orb looks the same on every launch and in every snapshot.
    static let all: [Mote] = {
        var seed: UInt64 = 0x5EED_A6E0
        func unit() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<54).map { _ in
            // Biased toward the rim: most motes ride the lit band, a few stray inward.
            let band = 1 - pow(unit(), 2.2) * 0.34
            return Mote(angle: unit() * 2 * .pi, band: band, size: 0.8 + pow(unit(), 2) * 3.6,
                        alpha: 0.25 + unit() * 0.6, speed: (unit() - 0.5) * 0.09, phase: unit() * 2 * .pi)
        }
    }()

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, radius: CGFloat, time: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        for m in all {
            let a = m.angle + time * m.speed
            let r = radius * (m.band - 0.03 + 0.012 * sin(time * 0.4 + m.phase))
            let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            let twinkle = 0.75 + 0.25 * sin(time * 0.9 + m.phase)
            let rect = CGRect(x: p.x - m.size / 2, y: p.y - m.size / 2, width: m.size, height: m.size)
            ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(m.alpha * twinkle)))
        }
    }
}
