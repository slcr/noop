import SwiftUI

/// How the wearer's day looks on the coach: slumped with heavy lids after a poor night, lively after a good one.
public enum CoachMood: Sendable {
    case tired, steady, rested
}

/// How the coach holds itself. Every value animates, so a move is a few of these joined by springs.
struct CoachPose: Equatable {
    /// -1…1: reaches to the left or right like a drop pulled sideways.
    var lean = 0.0
    /// Above 0 taller and slimmer, below 0 squashed.
    var stretch = 0.0
    /// 0…1: sinks into itself and spreads to one side.
    var slump = 0.0
    /// Off the ground, as a share of the size.
    var lift = 0.0
    /// Where the eyes look, as a share of the size.
    var gaze = CGSize.zero
    /// How far the eyes are open: 0 shut, 1 normal.
    var lid = 1.0
    /// -1…1: a slow wave along the edge, so a breathing body never looks stamped out.
    var ripple = 0.0

    static func resting(_ mood: CoachMood) -> CoachPose {
        switch mood {
        case .tired: CoachPose(slump: 1, gaze: CGSize(width: -0.03, height: 0.05), lid: 0.4)
        case .steady: CoachPose()
        case .rested: CoachPose(lid: 1.12)
        }
    }
}

/// NOOP's coach: a soft glowing body with white eyes, both its personality's. At rest it blinks and now and then does
/// the move its personality is known for; while it thinks it rocks from side to side, looks up, and a light turns
/// round it. Between moves a small one stands still, so the tab bar costs nothing.
public struct CoachAvatar: View {
    private let size: CGFloat
    private let animated: Bool
    private let thinking: Bool
    private let shown: CoachPersonality?
    private let mood: CoachMood
    private let pokes: Int
    private let held: CoachPose?

    @AppStorage(CoachPersonality.storageKey) private var chosen = CoachPersonality.standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var pose: CoachPose
    @State private var blinking = false
    @State private var wasThinking = false

    /// `personality` shows a given one instead of the stored choice. A new number of `pokes` makes it hop.
    public init(size: CGFloat, animated: Bool = true, thinking: Bool = false, personality: CoachPersonality? = nil,
                mood: CoachMood = .steady, pokes: Int = 0) {
        self.init(size: size, animated: animated, thinking: thinking, personality: personality, mood: mood, pokes: pokes,
                  held: nil)
    }

    /// `held` freezes one pose, for tests and previews.
    init(size: CGFloat, animated: Bool = true, thinking: Bool = false, personality: CoachPersonality?,
         mood: CoachMood = .steady, pokes: Int = 0, held: CoachPose?) {
        self.size = size
        self.animated = animated && held == nil
        self.thinking = thinking
        self.shown = personality
        self.mood = mood
        self.pokes = pokes
        self.held = held
        _pose = State(initialValue: held ?? .resting(mood))
    }

    private var personality: CoachPersonality { shown ?? chosen }
    private var shape: CoachBody { CoachBody(personality, pose) }
    private var moves: Bool { animated && !motion.poseStill(reduceMotion) }
    /// A big one also breathes and says hello.
    private var big: Bool { size >= 100 }

    public var body: some View {
        ZStack {
            CoachGlow(personality: personality, busy: thinking, moving: animated)
            // A soft light from the top left, so it reads as round.
            // It reaches past the frame like a stretched body does.
            RadialGradient(colors: [.white.opacity(0.45), .clear], center: UnitPoint(x: 0.39, y: 0.34),
                           startRadius: 0, endRadius: size * 0.55)
                .padding(-size * 0.3)
            face
            // Twice the width: the clip below takes the outer half.
            shape.stroke(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.1)],
                                        startPoint: .top, endPoint: .bottom),
                         lineWidth: min(max(1.5, size * 0.036), 3))
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .background { glow }
        // The protector makes room above its head for the halo, which passes behind it.
        .scaleEffect(personality == .protector ? 0.88 : 1, anchor: .bottom)
        .background(alignment: .top) { if personality == .protector { halo } }
        .offset(y: -pose.lift * size)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: Act(moves: moves, thinking: thinking, mood: mood, pokes: pokes)) { await live() }
    }

    /// The body's own colours, blurred behind it, and a turning light while it thinks.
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
        .rotationEffect(.degrees(pose.lean * 9 + pose.slump * 4))
        .offset(x: faceOffset.width * size, y: faceOffset.height * size)
    }

    /// The face rides on the body and looks around on it.
    private var faceOffset: CGSize {
        let rest = personality == .commander ? 0.06 : -0.03
        let x = pose.lean * 0.21 - pose.slump * 0.03
        let y = rest - pose.stretch * 0.12 + pose.slump * 0.1
        return CGSize(width: x + pose.gaze.width, height: y + pose.gaze.height)
    }

    private func pair<Eye: View>(spacing: CGFloat, @ViewBuilder eye: (_ left: Bool) -> Eye) -> some View {
        HStack(spacing: size * spacing) {
            eye(true)
            eye(false)
        }
        .scaleEffect(y: blinking ? 0.1 : max(pose.lid, 0.1))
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

    /// Floats over the head and tips with it.
    private var halo: some View {
        let x: CGFloat = pose.lean * size * 0.34
        let y: CGFloat = (0.015 - pose.stretch * 0.2 + pose.slump * 0.18) * size
        let tip = Angle.degrees(-5 + pose.lean * 14)
        return Ellipse()
            .stroke(LinearGradient(colors: [.white, Color(hex: "#FFFBEF")],
                                   startPoint: .top, endPoint: .bottom), lineWidth: size * 0.06)
            .frame(width: size * 0.5, height: size * 0.15)
            .shadow(color: Color(hex: "#FFE45C").opacity(0.9), radius: size * 0.045)
            .rotationEffect(tip)
            .offset(x: x, y: y)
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
                    .scaleEffect(y: blinking ? 0.1 : max(pose.lid, 0.1))
                    .offset(x: pose.gaze.width * size * 0.7, y: pose.gaze.height * size * 0.7)
            }
    }

    // MARK: Motion

    /// What a running performance depends on. A change starts a new one.
    private struct Act: Equatable {
        let moves, thinking: Bool
        let mood: CoachMood
        let pokes: Int
    }

    private func to(_ next: CoachPose, _ animation: Animation, hold: Double) async {
        guard !Task.isCancelled else { return }
        withAnimation(animation) { pose = next }
        try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
    }

    /// The task ends when the avatar leaves the screen.
    private func live() async {
        let rest = held ?? .resting(thinking ? .steady : mood)
        let finished = wasThinking && !thinking
        wasThinking = thinking
        blinking = false
        guard moves else {
            withAnimation(motion.poseStill(reduceMotion) ? nil : NoopMotion.card) { pose = rest }
            return
        }
        if thinking { return await think() }
        if finished || (big && mood != .tired) {
            await hop(rest)
        } else {
            await to(rest, NoopMotion.card, hold: 0.4)
        }
        while !Task.isCancelled {
            await wait(Double.random(in: 1.8...4.2), rest)
            if Task.isCancelled { return }
            if mood == .tired {
                if Bool.random() { await peek(rest) }
            } else if Double.random(in: 0...1) < (mood == .rested || big ? 0.6 : 0.35) {
                await signature(rest)
            } else {
                await blink()
            }
        }
    }

    private func wait(_ seconds: Double, _ rest: CoachPose) async {
        guard big else {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return
        }
        var breath = rest
        breath.stretch += 0.16
        breath.ripple = Bool.random() ? 1 : -1
        await to(breath, .easeInOut(duration: seconds / 2), hold: seconds / 2)
        await to(rest, .easeInOut(duration: seconds / 2), hold: seconds / 2)
    }

    private func blink() async {
        withAnimation(.easeIn(duration: 0.07)) { blinking = true }
        try? await Task.sleep(nanoseconds: 110_000_000)
        withAnimation(.easeOut(duration: 0.12)) { blinking = false }
    }

    private static let bouncy = Animation.spring(response: 0.34, dampingFraction: 0.5)

    /// Crouch, jump, land and settle.
    private func hop(_ rest: CoachPose, height: Double = 0.16) async {
        await to(CoachPose(stretch: -0.7), .easeOut(duration: 0.14), hold: 0.14)
        await to(CoachPose(stretch: 0.7, lift: height), .easeOut(duration: 0.2), hold: 0.2)
        await to(CoachPose(stretch: 0.2), .easeIn(duration: 0.16), hold: 0.16)
        await to(CoachPose(stretch: -0.55), .easeOut(duration: 0.09), hold: 0.09)
        await to(rest, Self.bouncy, hold: 0.5)
    }

    /// The move each personality is known for.
    private func signature(_ rest: CoachPose) async {
        let side = Bool.random() ? 1.0 : -1.0
        switch personality {
        case .analyst:
            // Tilts closer and reads along a line, then looks up.
            await to(CoachPose(lean: 0.3 * side, gaze: CGSize(width: -0.06, height: 0.02)), NoopMotion.card, hold: 0.45)
            await to(CoachPose(lean: 0.3 * side, gaze: CGSize(width: 0.07, height: 0.02)), .easeInOut(duration: 0.7), hold: 0.8)
            await to(CoachPose(stretch: 0.25, gaze: CGSize(width: 0, height: -0.04)), Self.bouncy, hold: 0.5)
        case .protector:
            // One long, calm breath with closed eyes.
            await to(CoachPose(stretch: 0.45, lid: 0.1), .easeInOut(duration: 1.3), hold: 1.4)
            await to(CoachPose(stretch: -0.25, lid: 0.1), .easeInOut(duration: 1.5), hold: 1.5)
        case .friend:
            // Wiggles and hops.
            await to(CoachPose(lean: 0.28 * side), Self.bouncy, hold: 0.2)
            await to(CoachPose(lean: -0.28 * side), Self.bouncy, hold: 0.2)
            return await hop(rest)
        case .commander:
            // Pulls back and lunges, ready to go.
            await to(CoachPose(lean: -0.3 * side, stretch: -0.35), .easeOut(duration: 0.25), hold: 0.28)
            await to(CoachPose(lean: 0.95 * side, stretch: 0.15), .spring(response: 0.28, dampingFraction: 0.6), hold: 0.7)
        }
        await to(rest, Self.bouncy, hold: 0.5)
    }

    /// Opens its eyes for a moment and sinks back.
    private func peek(_ rest: CoachPose) async {
        await to(CoachPose(slump: 0.7, gaze: CGSize(width: -0.03, height: 0.01), lid: 0.85), .easeInOut(duration: 0.5), hold: 0.9)
        await blink()
        await to(rest, .easeInOut(duration: 0.8), hold: 0.8)
    }

    private func think() async {
        var side = 1.0
        while !Task.isCancelled {
            await to(CoachPose(lean: 0.38 * side, stretch: 0.2, gaze: CGSize(width: 0.02 * side, height: -0.06)),
                     .easeInOut(duration: 0.55), hold: 0.5)
            if Int.random(in: 0..<4) == 0 { await blink() }
            side = -side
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

/// The body: a circle squared off by `squareness` and widened towards the bottom by `foot`, bent by its pose.
/// It stands on the lower edge; `height` under 1 makes it squat. A strong lean reaches past the rect.
struct CoachBody: Shape {
    private let squareness, foot, height: Double
    private var lean, stretch, slump, ripple: Double

    init(_ personality: CoachPersonality, _ pose: CoachPose = CoachPose()) {
        (squareness, foot, height) = switch personality {
        case .analyst: (3.6, 0, 1)
        case .protector: (2.2, 0.12, 1)
        case .friend: (2, 0, 1)
        case .commander: (4.2, 0.06, 0.86)
        }
        (lean, stretch, slump, ripple) = (pose.lean, pose.stretch, pose.slump, pose.ripple)
    }

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(lean, stretch), AnimatablePair(slump, ripple)) }
        set {
            (lean, stretch) = (newValue.first.first, newValue.first.second)
            (slump, ripple) = (newValue.second.first, newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        func squared(_ v: Double) -> Double { (v < 0 ? -1 : 1) * pow(abs(v), 2 / squareness) }
        let angles = stride(from: 0.0, to: 360, by: 2).map { $0 * .pi / 180 }
        // The resting outline, with y up from -1 on the ground to 1.
        let rest = angles.map { a in
            let y = squared(sin(a))
            return CGPoint(x: squared(cos(a)) * (1 - foot * y), y: y)
        }
        let widest = rest.map(\.x).max() ?? 1
        let tall = height * (1 + stretch * 0.22) * (1 - slump * 0.2)
        let wide = (1 - stretch * 0.13) / 2
        var path = Path()
        path.addLines(zip(angles, rest).map { angle, point in
            let h = (point.y + 1) / 2
            var x = point.x / widest
            // Leaning pulls the foot thin and the head along; slumping spills to the right.
            x *= 1 - abs(lean) * 0.32 * (1 - h)
            x += lean * 0.7 * pow(h, 1.2)
            x += slump * ((1 - h) * max(0, x) * 0.24 - h * 0.14)
            x *= 1 + ripple * 0.035 * sin(3 * angle)
            return CGPoint(x: rect.midX + x * wide * rect.width, y: rect.maxY - h * tall * rect.height)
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
        CoachAvatar(size: 58, mood: .tired)
    }
    .padding(40)
    .background(StrandPalette.surfaceBase)
}
#endif
