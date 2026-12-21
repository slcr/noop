import SwiftUI

/// How the wearer's day looks in the coach's eyes: heavy lids after a poor night, wide open after a good one.
public enum CoachMood: Sendable {
    case tired, steady, rested

    var lid: CGFloat {
        switch self {
        case .tired: 0.45
        case .steady: 1
        case .rested: 1.12
        }
    }
    /// Tired eyes also sit a little lower.
    var drop: CGFloat { self == .tired ? 0.05 : 0 }
}

/// NOOP's coach: a glowing body with white eyes, both its personality's. It blinks and glances around at rest; while it
/// is thinking it looks up, breathes, and a light turns round it.
public struct CoachAvatar: View {
    private let size: CGFloat
    private let animated: Bool
    private let thinking: Bool
    private let shown: CoachPersonality?
    private let mood: CoachMood

    @AppStorage(CoachPersonality.storageKey) private var chosen = CoachPersonality.standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var blinking = false
    @State private var gaze = CGSize.zero
    @State private var pulsing = false

    /// `personality` shows a given one instead of the stored choice.
    public init(size: CGFloat, animated: Bool = true, thinking: Bool = false, personality: CoachPersonality? = nil,
                mood: CoachMood = .steady) {
        self.size = size
        self.animated = animated
        self.thinking = thinking
        self.shown = personality
        self.mood = mood
    }

    private var personality: CoachPersonality { shown ?? chosen }
    /// It is awake whenever it works.
    private var eyes: CoachMood { thinking ? .steady : mood }
    private var shape: CoachBody { CoachBody(personality) }
    private var moves: Bool { animated && !motion.poseStill(reduceMotion) }

    public var body: some View {
        ZStack {
            CoachGlow(personality: personality, busy: thinking, moving: animated)
            // A soft light from the top left, so it reads as round.
            RadialGradient(colors: [.white.opacity(0.45), .clear], center: UnitPoint(x: 0.32, y: 0.24),
                           startRadius: 0, endRadius: size * 0.55)
            face
            // Twice the width: the clip below takes the outer half.
            shape.stroke(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.1)],
                                        startPoint: .top, endPoint: .bottom),
                         lineWidth: min(max(1.5, size * 0.036), 3))
        }
        .clipShape(shape)
        .background { glow }
        // The protector makes room above its head for the halo, which passes behind it.
        .scaleEffect(personality == .protector ? 0.88 : 1, anchor: .bottom)
        .background(alignment: .top) { if personality == .protector { halo } }
        .scaleEffect(pulsing ? 1.04 : 1)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: moves) { await idle() }
        .onAppear(perform: updatePulse)
        .onChange(of: thinking) { _ in updatePulse() }
        .onChange(of: moves) { _ in updatePulse() }
    }

    /// The orb's own colours, blurred behind it, and a turning light while it thinks.
    private var glow: some View {
        ZStack {
            CoachGlow(personality: personality, moving: false)
                .clipShape(shape)
                .blur(radius: max(size / 9, 3))
                .opacity(thinking ? 0.75 : 0.5)
            if thinking && moves { ThinkingLight(colors: personality.ring, shape: shape, blur: size * 0.1) }
        }
        .allowsHitTesting(false)
    }

    // MARK: Face

    private var face: some View {
        Group {
            switch personality {
            case .analyst: glasses
            case .protector: pair(spacing: 0.1) { left in
                Ellipse().fill(.white).frame(width: size * 0.23, height: size * 0.145)
                    .rotationEffect(.degrees(left ? -7 : 7))
            }
            case .friend: pair(spacing: 0.13) { _ in
                Ellipse().fill(.white).frame(width: size * 0.17, height: size * 0.25)
            }
            case .commander: pair(spacing: 0.07) { left in
                FirmEye().fill(.white).frame(width: size * 0.27, height: size * 0.23)
                    .scaleEffect(x: left ? 1 : -1)
            }
            .overlay(alignment: .top) { brows }
            }
        }
        .shadow(color: .black.opacity(0.2), radius: size * 0.02, y: size * 0.012)
        .offset(x: gaze.width * size, y: (gaze.height + (personality == .commander ? 0.06 : -0.03) + eyes.drop) * size)
        .animation(.easeInOut(duration: 0.4), value: eyes)
    }

    private func pair<Eye: View>(spacing: CGFloat, @ViewBuilder eye: (_ left: Bool) -> Eye) -> some View {
        HStack(spacing: size * spacing) {
            eye(true)
            eye(false)
        }
        .scaleEffect(y: blinking ? 0.1 : eyes.lid)
    }

    /// Two heavy brows pulled down to the nose. They stay put through a blink.
    private var brows: some View {
        HStack(spacing: size * 0.005) {
            ForEach([17.0, -17.0], id: \.self) { angle in
                Capsule().fill(Color(hex: "#8E1230"))
                    .frame(width: size * 0.32, height: size * 0.085)
                    .rotationEffect(.degrees(angle))
            }
        }
        .offset(y: -size * 0.03)
    }

    private var halo: some View {
        Ellipse()
            .stroke(LinearGradient(colors: [.white, Color(hex: "#FFFBEF")],
                                   startPoint: .top, endPoint: .bottom), lineWidth: size * 0.06)
            .frame(width: size * 0.5, height: size * 0.15)
            .shadow(color: Color(hex: "#FFE45C").opacity(0.9), radius: size * 0.045)
            .rotationEffect(.degrees(-5))
            .offset(y: size * 0.015)
    }

    /// Big square-ish lenses with pupils that follow its gaze.
    private var glasses: some View {
        ZStack {
            Capsule().fill(.white).frame(width: size * 0.2, height: size * 0.04)
            HStack(spacing: size * 0.07) { lens; lens }
        }
        .offset(y: -size * 0.02)
    }

    private var lens: some View {
        RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
            .fill(.white)
            .frame(width: size * 0.29, height: size * 0.27)
            .overlay {
                Ellipse().fill(Color(hex: "#0B3B45"))
                    .frame(width: size * 0.1, height: size * 0.13)
                    .scaleEffect(y: blinking ? 0.1 : eyes.lid)
                    .offset(x: gaze.width * size * 0.7, y: gaze.height * size * 0.7)
            }
    }

    // MARK: Motion

    private func updatePulse() {
        guard thinking, moves else {
            withAnimation(.easeOut(duration: 0.3)) {
                pulsing = false
                gaze = .zero
            }
            return
        }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { gaze = CGSize(width: 0.05, height: -0.07) }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulsing = true }
    }

    /// One blink or glance every few seconds. The task ends when the avatar leaves the screen.
    private func idle() async {
        guard moves else {
            blinking = false
            gaze = .zero
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64.random(in: 2_200_000_000...5_500_000_000))
            if Task.isCancelled { return }
            if Bool.random(), !thinking {
                let glance = [CGSize(width: -0.07, height: 0), CGSize(width: 0.07, height: 0),
                              CGSize(width: 0.04, height: -0.04)].randomElement() ?? .zero
                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { gaze = glance }
                try? await Task.sleep(nanoseconds: 900_000_000)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { gaze = .zero }
            }
            withAnimation(.easeIn(duration: 0.07)) { blinking = true }
            try? await Task.sleep(nanoseconds: 110_000_000)
            withAnimation(.easeOut(duration: 0.12)) { blinking = false }
        }
    }
}

/// Shown only while the coach thinks and may move, so it starts turning when it appears.
private struct ThinkingLight: View {
    let colors: [Color]
    let shape: CoachBody
    let blur: CGFloat
    @State private var turning = false

    var body: some View {
        AngularGradient(colors: colors, center: .center)
            .scaleEffect(1.5)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .clipShape(shape)
            .scaleEffect(1.14)
            .blur(radius: blur)
            .opacity(0.85)
            .onAppear {
                withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) { turning = true }
            }
    }
}

/// The body: a circle squared off by `squareness` and narrowed towards the bottom by `taper`.
/// `height` under 1 makes it squat, standing on the bottom edge.
struct CoachBody: Shape {
    private let squareness: Double
    private let taper: Double
    private let height: Double

    init(_ personality: CoachPersonality) {
        (squareness, taper, height) = switch personality {
        case .analyst: (3.6, 0, 1)
        case .protector: (2.2, -0.12, 1)
        case .friend: (2, 0, 1)
        case .commander: (4.2, -0.06, 0.86)
        }
    }

    func path(in rect: CGRect) -> Path {
        let points = stride(from: 0.0, to: 360, by: 2).map { degrees -> CGPoint in
            let angle = degrees * .pi / 180
            func squared(_ v: Double) -> Double { (v < 0 ? -1 : 1) * pow(abs(v), 2 / squareness) }
            let y = squared(sin(angle))
            return CGPoint(x: squared(cos(angle)) * (1 - taper * y), y: y)
        }
        let widest = points.map(\.x).max() ?? 1
        var path = Path()
        path.addLines(points.map {
            CGPoint(x: rect.midX + $0.x / widest * rect.width / 2, y: rect.maxY + ($0.y - 1) * height * rect.height / 2)
        })
        path.closeSubpath()
        return path
    }
}

/// A determined left eye: its lid falls towards the nose.
private struct FirmEye: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.12))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.38))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.12),
                      control1: CGPoint(x: rect.maxX - rect.width * 0.05, y: rect.maxY + rect.height * 0.2),
                      control2: CGPoint(x: rect.minX, y: rect.maxY + rect.height * 0.2))
        path.closeSubpath()
        return path
    }
}

#if DEBUG
#Preview("Coach avatar") {
    HStack(spacing: 24) {
        ForEach(CoachPersonality.allCases, id: \.self) { CoachAvatar(size: 120, personality: $0) }
        CoachAvatar(size: 58, thinking: true)
    }
    .padding(40)
    .background(StrandPalette.surfaceBase)
}
#endif
