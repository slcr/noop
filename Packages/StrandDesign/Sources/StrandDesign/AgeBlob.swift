import SwiftUI

/// The Body Age hero: a soft, slowly shifting blob lit along its edge in the age colour, with motes
/// drifting in the light. Every few seconds thin plasma filaments reach from the middle to the edge, like
/// a plasma lamp, and fade again. The middle is the card surface, so content keeps the normal text colours in
/// light and dark mode. Holds one still shape when motion is quiet.
public struct AgeBlob<Content: View>: View {
    private let tone: AgeTone
    private let framesPerSecond: Double
    private let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var motion = NoopMotionState.shared

    /// A small blob on a busy page can run at fewer `framesPerSecond`: its edge barely moves per frame.
    public init(tone: AgeTone, framesPerSecond: Double = 60, @ViewBuilder content: @escaping () -> Content) {
        self.tone = tone; self.framesPerSecond = framesPerSecond; self.content = content
    }

    public var body: some View {
        let art = AgeBlobArt(ramp: ScoreRamp.age(tone), inner: tone == .older ? StrandPalette.metricCyan : StrandPalette.zone2,
                             core: StrandPalette.surfaceRaised, dark: scheme == .dark)
        ZStack {
            Group {
                if motion.poseStill(reduceMotion) {
                    Canvas { ctx, size in art.draw(&ctx, size: size, time: 4) }
                } else {
                    TimelineView(.animation(minimumInterval: 1 / framesPerSecond)) { timeline in
                        Canvas { ctx, size in
                            art.draw(&ctx, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
                        }
                    }
                }
            }
            .accessibilityHidden(true)
            content()
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Draws one frame of the blob. Outside `AgeBlob` because a generic type cannot hold stored statics.
private struct AgeBlobArt {
    let ramp: ScoreRamp
    /// The colour of the filaments' inner tips: yellow with mint, turquoise with orange.
    let inner: Color
    let core: Color
    let dark: Bool

    private struct Mote { let angle, depth, size, alpha, speed, phase: Double }

    /// A fixed set, so the blob looks the same on every launch.
    private static let motes: [Mote] = {
        var seed: UInt64 = 0x5EED_A6E0
        func unit() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<70).map { _ in
            // Most ride the lit edge, a few stray inward.
            Mote(angle: unit() * 2 * .pi, depth: 0.97 - pow(unit(), 1.8) * 0.36, size: 1.2 + pow(unit(), 2) * 5,
                 alpha: 0.3 + unit() * 0.6, speed: (unit() - 0.5) * 0.10, phase: unit() * 2 * .pi)
        }
    }()

    /// The edge at an angle, as a share of the base radius: three slow waves that never line up twice.
    private func edge(_ a: Double, _ t: Double) -> Double {
        1 + 0.034 * sin(2 * a + t * 0.42) + 0.022 * sin(3 * a - t * 0.31 + 1.3) + 0.010 * sin(5 * a + t * 0.53 + 0.6)
    }

    private func shape(center c: CGPoint, radius: CGFloat, time: Double) -> Path {
        var p = Path()
        for i in 0..<120 {
            let a = Double(i) / 120 * 2 * .pi, r = radius * edge(a, time)
            let point = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }

    /// One discharge every `period` seconds, lasting `burst`.
    private static let period = 9.0, burst = 2.8

    /// A repeatable 0…1 value for a discharge and a slot in it.
    private static func pick(_ cycle: Double, _ slot: Double) -> Double {
        let v = sin(cycle * 12.9898 + slot * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    /// The filaments of the current discharge. The number is drawn over them. They fade in and out smoothly and never strobe.
    private func drawPlasma(_ ctx: inout GraphicsContext, center c: CGPoint, radius: CGFloat, side: CGFloat, time t: Double) {
        let cycle = (t / Self.period).rounded(.down), local = t - cycle * Self.period
        guard local < Self.burst else { return }
        struct Filament { let path: Path, root: CGPoint, tip: CGPoint, strength: Double }
        var filaments: [Filament] = []
        for i in 0..<5 {
            let slot = Double(i)
            // Filaments start a little apart, so the discharge spreads instead of switching on.
            let start = slot * 0.16, life = (local - start) / (Self.burst - 0.64)
            guard life > 0, life < 1 else { continue }
            let strength = sin(life * .pi) * (0.82 + 0.18 * sin(t * 7 + slot * 2))
            let aim = (slot + Self.pick(cycle, slot)) / 5 * 2 * .pi + 0.35 * sin(t * 0.9 + slot * 1.7)
            let end = radius * edge(aim, t) * 0.985, from = radius * 0.40
            let tip = CGPoint(x: c.x + end * cos(aim), y: c.y + end * sin(aim))
            let root = CGPoint(x: c.x + from * cos(aim), y: c.y + from * sin(aim))

            var bolt = Path()
            for n in 0...44 {
                let u = Double(n) / 44
                // Pinned at both ends, wandering in between.
                let sway = sin(u * .pi) * (0.10 * sin(u * 7 + t * 2.3 + slot * 3) + 0.024 * sin(u * 15 - t * 3.6 + slot * 5)
                                           + 0.010 * sin(u * 31 + t * 6.5 + slot))
                let a = aim + sway * 1.6, r = from + (end - from) * u
                let point = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                if n == 0 { bolt.move(to: point) } else { bolt.addLine(to: point) }
            }
            filaments.append(Filament(path: bolt, root: root, tip: tip, strength: strength))
        }
        guard !filaments.isEmpty else { return }
        // On the light core the deep tip reads as a crack, so light mode uses the vivid middle tone.
        let hue = dark ? ramp.tip : ramp.colors[ramp.colors.count / 2]

        /// The filament's colour from its inner tip to where it lands.
        func body(_ f: Filament) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [
                .init(color: inner.opacity(0), location: 0), .init(color: inner.opacity(f.strength * 0.34), location: 0.16),
                .init(color: inner.opacity(f.strength * 0.36), location: 0.24), .init(color: hue.opacity(f.strength), location: 0.60),
                .init(color: hue.opacity(f.strength), location: 1),
            ]), startPoint: f.root, endPoint: f.tip)
        }
        /// The hot white core, only on the outer part so the tips keep their colour.
        func core(_ f: Filament) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [
                .init(color: .white.opacity(0), location: 0.35), .init(color: .white.opacity(f.strength), location: 1),
            ]), startPoint: f.root, endPoint: f.tip)
        }
        // All glows share one blurred layer: a layer each would cost a blur pass each.
        ctx.drawLayer { glow in
            glow.addFilter(.blur(radius: side * 0.014))
            for f in filaments {
                glow.stroke(f.path, with: body(f), style: StrokeStyle(lineWidth: side * 0.020, lineCap: .round))
                // Where it lands, the edge lights up.
                let spot = side * 0.045
                glow.fill(Path(ellipseIn: CGRect(x: f.tip.x - spot, y: f.tip.y - spot, width: spot * 2, height: spot * 2)),
                          with: .color(ramp.colors[0].opacity(f.strength)))
            }
        }
        for f in filaments {
            ctx.stroke(f.path, with: body(f), style: StrokeStyle(lineWidth: max(0.8, side * 0.0073), lineCap: .round, lineJoin: .round))
            ctx.stroke(f.path, with: core(f), style: StrokeStyle(lineWidth: max(0.4, side * 0.0033), lineCap: .round, lineJoin: .round))
        }
    }

    func draw(_ ctx: inout GraphicsContext, size: CGSize, time t: Double) {
        let side = min(size.width, size.height)
        let c = CGPoint(x: size.width / 2, y: size.height / 2), radius = side * 0.40
        let blob = shape(center: c, radius: radius, time: t)
        // Line and mote sizes are set for the page's 300-point blob and shrink with a smaller one.
        let scale = max(0.4, min(1, side / 300))
        let light = GraphicsContext.Shading.conicGradient(
            Gradient(colors: ramp.colors + ramp.colors.reversed()), center: c, angle: .radians(t * 0.08))

        // Glow outside.
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: side * 0.045))
            layer.opacity = dark ? 0.55 : 0.45
            layer.fill(blob, with: light)
        }
        ctx.fill(blob, with: .color(core))
        // Light falling inward from the edge, following its shape.
        ctx.drawLayer { layer in
            layer.clip(to: blob)
            layer.drawLayer { inner in
                inner.addFilter(.blur(radius: side * 0.05))
                inner.opacity = dark ? 0.75 : 0.8
                inner.stroke(blob, with: light, lineWidth: side * 0.13)
            }
            drawPlasma(&layer, center: c, radius: radius, side: side, time: t)
            for m in Self.motes {
                let a = m.angle + t * m.speed
                let r = radius * edge(a, t) * (m.depth + 0.014 * sin(t * 0.4 + m.phase))
                let twinkle = 0.7 + 0.3 * sin(t * 0.9 + m.phase)
                let d = m.size * scale
                let rect = CGRect(x: c.x + r * cos(a) - d / 2, y: c.y + r * sin(a) - d / 2, width: d, height: d)
                layer.fill(Path(ellipseIn: rect), with: .color(.white.opacity(m.alpha * twinkle)))
            }
        }
        ctx.stroke(blob, with: light, lineWidth: 2 * max(0.7, scale))
    }
}

/// A soft wash of the age colours for the top of a screen, fading into the canvas.
public struct AgeAurora: View {
    private let tone: AgeTone
    @Environment(\.colorScheme) private var scheme
    public init(tone: AgeTone) { self.tone = tone }

    public var body: some View {
        let ramp = ScoreRamp.age(tone)
        let side = tone == .older ? StrandPalette.metricRose : StrandPalette.metricCyan
        let strength = scheme == .dark ? 0.28 : 0.30
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                wash(side, strength * 0.8, UnitPoint(x: 0, y: 0.15), w * 0.9)
                wash(ramp.colors[0], strength, UnitPoint(x: 1, y: 0.05), w * 1.0)
                wash(ramp.tip, strength * 0.8, UnitPoint(x: 0.5, y: 0.5), w * 0.8)
            }
            .frame(width: w, height: h)
            .mask(LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.55),
                                         .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
        .overlay(AtmosphericGrainOverlay(fadesBottom: true))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func wash(_ color: Color, _ opacity: Double, _ center: UnitPoint, _ radius: CGFloat) -> some View {
        RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: center, startRadius: 0, endRadius: radius)
    }
}

#Preview("AgeBlob") {
    AgeBlob(tone: .younger) { Text("31.9").font(StrandFont.number(60, weight: .bold)) }
        .frame(width: 300).padding().background(StrandPalette.surfaceBase)
}
