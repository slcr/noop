import SwiftUI

// The animated exercise figure: NOOP's own drawing, so it works offline and carries no third-party rights.
//
// A pose names only what a coach would: where the hips are, how far the trunk leans, and where hands and
// feet are planted. Elbows and knees are solved from those (two-bone IK), so limbs never stretch between
// keyframes and a hand on a rung stays on it. Units are metres for a person of about 1.70 m, floor at y = 0,
// facing right.

/// A region of the figure that can be lit up as worked.
public enum FigureMuscle: CaseIterable, Sendable {
    case chest, shoulders, triceps, biceps, forearms, upperBack, lats, lowerBack, abs, obliques, neck
    case glutes, quads, hamstrings, calves, hips
}

public struct FigurePose: Sendable {
    var hip: CGPoint
    /// Degrees from upright; positive tips forward (right). -90 lies on the back, 90 on the belly.
    var lean: Double
    var handNear: CGPoint
    var handFar: CGPoint
    var footNear: CGPoint
    var footFar: CGPoint
    /// Absolute foot angles in degrees (0 = flat, toes right). Nil: flat on the floor, else square to the shin.
    var toeNear: Double?
    var toeFar: Double?

    init(_ hx: Double, _ hy: Double, lean: Double = 0, hand: (Double, Double), foot: (Double, Double),
         hand2: (Double, Double)? = nil, foot2: (Double, Double)? = nil, toe: Double? = nil, toe2: Double? = nil) {
        func p(_ t: (Double, Double)) -> CGPoint { CGPoint(x: t.0, y: t.1) }
        hip = CGPoint(x: hx, y: hy)
        self.lean = lean
        handNear = p(hand)
        handFar = p(hand2 ?? (hand.0 + 0.04, hand.1 + 0.015))
        footNear = p(foot)
        footFar = p(foot2 ?? (foot.0 + 0.05, foot.1 + 0.012))
        toeNear = toe
        toeFar = toe2 ?? (foot2 == nil ? toe : nil)
    }

    static func mix(_ a: FigurePose, _ b: FigurePose, _ t: Double) -> FigurePose {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        func m(_ x: CGPoint, _ y: CGPoint) -> CGPoint { CGPoint(x: m(x.x, y.x), y: m(x.y, y.y)) }
        func m(_ x: Double?, _ y: Double?) -> Double? {
            guard x != nil || y != nil else { return nil }
            return m(x ?? 0, y ?? 0)
        }
        var out = a
        out.hip = m(a.hip, b.hip)
        out.lean = m(a.lean, b.lean)
        out.handNear = m(a.handNear, b.handNear)
        out.handFar = m(a.handFar, b.handFar)
        out.footNear = m(a.footNear, b.footNear)
        out.footFar = m(a.footFar, b.footFar)
        out.toeNear = m(a.toeNear, b.toeNear)
        out.toeFar = m(a.toeFar, b.toeFar)
        return out
    }
}

public struct ExerciseMotion: Sendable {
    enum Prop: Sendable {
        /// Wall bars seen from the side, at x.
        case wallBars(Double)
        case bench(Double, Double, height: Double)
        case wall(Double)
        case dumbbells, dumbbellsAlong, oneDumbbell, oneDumbbellAlong, kettlebell
        case dumbbellOnHips
        /// A band from the hands to an anchor.
        case band(Double, Double)
        /// A band stood on, from the floor to both hands.
        case bandFromFloor
        /// A band held between the hands, or worn around the ankles.
        case bandBetweenHands, bandAroundAnkles
        /// Gymnastic rings in the hands, on straps from a ceiling hook at x.
        case rings(Double)
        case abWheel, pushUpBars
        case mat(Double, Double)
        case bike
    }

    let poses: [FigurePose]
    let props: [Prop]
    /// What has to be visible across every keyframe, in metres. The floor is the lower edge.
    let left: Double
    let right: Double
    let top: Double
    /// Seconds from one keyframe to the next.
    let beat: Double
    let front: Bool
    /// Runs through the keyframes in a circle at an even pace (pedalling) instead of there and back.
    let cyclic: Bool

    init(_ poses: [FigurePose], props: [Prop] = [], beat: Double = 1.3, front: Bool = false, cyclic: Bool = false) {
        self.poses = poses
        self.props = props
        self.beat = beat
        self.front = front
        self.cyclic = cyclic
        var xs: [Double] = [], ys: [Double] = []
        for p in poses {
            let a = p.lean * .pi / 180
            // The top of the head, then every end point.
            xs += [p.hip.x + sin(a) * 0.76, p.handNear.x, p.handFar.x, p.footNear.x, p.footFar.x, p.hip.x]
            ys += [p.hip.y + cos(a) * 0.76, p.handNear.y, p.handFar.y, p.footNear.y, p.footFar.y, p.hip.y + 0.1]
        }
        for prop in props {
            switch prop {
            case .wallBars(let x), .wall(let x), .band(let x, _): xs.append(x)
            case .bench(let a, let b, _), .mat(let a, let b): xs += [a, b]
            // Room for the ring above the hand and a piece of its strap.
            case .rings: ys.append((poses.map { max($0.handNear.y, $0.handFar.y) }.max() ?? 0) + 0.32)
            case .bike: xs += [BikeShape.rear.x - BikeShape.wheel, BikeShape.front.x + BikeShape.wheel]
            default: break
            }
        }
        left = (xs.min() ?? -0.8) - 0.12
        right = (xs.max() ?? 0.8) + 0.12
        top = (ys.max() ?? 1.8) + 0.12
    }

    /// The pose at a moment: keyframes there and back, easing and resting briefly at each end.
    func pose(at time: Double) -> FigurePose {
        guard poses.count > 1 else { return poses[0] }
        if cyclic {
            let position = (time / beat).truncatingRemainder(dividingBy: Double(poses.count))
            let from = min(poses.count - 1, max(0, Int(position)))
            return .mix(poses[from], poses[(from + 1) % poses.count], position - Double(from))
        }
        let legs = (poses.count - 1) * 2
        let position = (time / beat).truncatingRemainder(dividingBy: Double(legs))
        let leg = min(legs - 1, max(0, Int(position)))
        let raw = min(1, (position - Double(leg)) / 0.82)
        let eased = raw * raw * (3 - 2 * raw)
        let last = poses.count - 1
        let from = leg < last ? leg : legs - leg
        let to = leg < last ? leg + 1 : legs - leg - 1
        return .mix(poses[from], poses[to], eased)
    }
}

/// The gravel bike's fixed points in metres. The riding poses are laid out on them.
enum BikeShape {
    static let wheel = 0.35, crank = 0.17
    static let rear = CGPoint(x: -0.55, y: wheel), front = CGPoint(x: 0.53, y: wheel)
    static let bottom = CGPoint(x: -0.10, y: 0.29), saddle = CGPoint(x: -0.27, y: 0.90)
    static let head = CGPoint(x: 0.36, y: 0.80), bar = CGPoint(x: 0.44, y: 0.92)
    /// How far the ankle sits above the pedal.
    static let ankle = 0.07
}

/// The looping figure for one library exercise. Draws nothing for an unknown id.
public struct ExerciseFigure: View {
    private let motion: ExerciseMotion?
    private let primary: Set<FigureMuscle>
    private let secondary: Set<FigureMuscle>
    private let animated: Bool
    private let fixedTime: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var quiet = NoopMotionState.shared

    /// `animated: false` shows the working position, for lists.
    public init(exerciseId: String, primary: Set<FigureMuscle>, secondary: Set<FigureMuscle> = [],
                animated: Bool = true, fixedTime: Double? = nil) {
        motion = ExerciseMotion.all[exerciseId]
        self.primary = primary
        self.secondary = secondary
        self.animated = animated
        self.fixedTime = fixedTime
    }

    public static func exists(_ id: String) -> Bool { ExerciseMotion.all[id] != nil }

    public var body: some View {
        if let motion {
            Group {
                if let fixedTime {
                    canvas(motion, motion.pose(at: fixedTime))
                } else if animated, !quiet.poseStill(reduceMotion), motion.poses.count > 1 {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                        canvas(motion, motion.pose(at: context.date.timeIntervalSinceReferenceDate))
                    }
                } else {
                    canvas(motion, motion.poses[min(1, motion.poses.count - 1)])
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func canvas(_ motion: ExerciseMotion, _ pose: FigurePose) -> some View {
        Canvas { context, size in
            FigurePainter(motion: motion, pose: pose, primary: primary, secondary: secondary, size: size)
                .draw(in: &context)
        }
        .clipped()
    }
}

private struct FigurePainter {
    let motion: ExerciseMotion
    let pose: FigurePose
    let primary: Set<FigureMuscle>
    let secondary: Set<FigureMuscle>
    let size: CGSize

    private static let trunk = 0.50, shoulderAt = 0.45, upperArm = 0.28, foreArm = 0.29, thigh = 0.43, shin = 0.42

    /// Fits the whole movement; a short one is not blown up past a 1.55 m view.
    private var scale: Double {
        min(size.height / max(1.55, motion.top + 0.12), size.width / max(1.55, motion.right - motion.left))
    }
    private var midX: Double { (motion.left + motion.right) / 2 }

    private func at(_ p: CGPoint) -> CGPoint {
        let floor = (size.height + max(0.9, motion.top - 0.04) * scale) / 2
        return CGPoint(x: size.width / 2 + (p.x - midX) * scale, y: floor - p.y * scale)
    }

    // MARK: Geometry (metres)

    private func along(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    /// Unit direction and its left-hand normal, which is the body's front for a trunk or a leg pointing away
    /// from the hips. (Trunk: the front is the right-hand side, hence the sign at its call sites.)
    private func frame(_ a: CGPoint, _ b: CGPoint) -> (d: CGPoint, n: CGPoint) {
        let dx = b.x - a.x, dy = b.y - a.y, len = max(1e-6, (dx * dx + dy * dy).squareRoot())
        let d = CGPoint(x: dx / len, y: dy / len)
        return (d, CGPoint(x: -d.y, y: d.x))
    }

    /// Two-bone IK: the middle joint, and the end pulled in when the target is out of reach.
    private func solve(_ root: CGPoint, _ target: CGPoint, _ l1: Double, _ l2: Double, bend: Double) -> (mid: CGPoint, end: CGPoint) {
        let f = frame(root, target)
        let raw = hypot(target.x - root.x, target.y - root.y)
        // Nearly straight is meant to be straight: two centimetres short would already show as a bent knee.
        let d = raw > l1 + l2 - 0.02 ? l1 + l2 - 0.0005 : max(raw, abs(l1 - l2) + 0.02)
        let a = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        let h = max(0, l1 * l1 - a * a).squareRoot() * bend
        // An elbow or a knee never sinks into the floor.
        return (CGPoint(x: root.x + f.d.x * a + f.n.x * h, y: max(0.05, root.y + f.d.y * a + f.n.y * h)),
                CGPoint(x: root.x + f.d.x * d, y: root.y + f.d.y * d))
    }

    // MARK: Painting

    /// A limb with round ends whose thickness changes along its length.
    private func taper(_ a: CGPoint, _ b: CGPoint, _ ra: Double, _ rb: Double, bulge: Double = 0) -> Path {
        let f = frame(a, b), pa = at(a), pb = at(b), m = at(along(a, b, 0.42))
        let n = CGPoint(x: f.n.x, y: -f.n.y), ua = ra * scale, ub = rb * scale
        let um = (ra * 0.58 + rb * 0.42 + bulge) * scale
        func off(_ p: CGPoint, _ r: Double) -> CGPoint { CGPoint(x: p.x + n.x * r, y: p.y + n.y * r) }
        func control(_ s: Double) -> CGPoint {
            let mid = off(m, um * s), s1 = off(pa, ua * s), s2 = off(pb, ub * s)
            return CGPoint(x: 2 * mid.x - (s1.x + s2.x) / 2, y: 2 * mid.y - (s1.y + s2.y) / 2)
        }
        var p = Path()
        p.move(to: off(pa, ua))
        p.addQuadCurve(to: off(pb, ub), control: control(1))
        p.addLine(to: off(pb, -ub))
        p.addQuadCurve(to: off(pa, -ua), control: control(-1))
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: pa.x - ua, y: pa.y - ua, width: ua * 2, height: ua * 2))
        p.addEllipse(in: CGRect(x: pb.x - ub, y: pb.y - ub, width: ub * 2, height: ub * 2))
        return p
    }

    private func fill(_ g: inout GraphicsContext, _ path: Path, _ color: Color) {
        g.fill(path, with: .color(color), style: FillStyle(eoFill: false))
    }

    private func body(_ far: Bool) -> Color { far ? StrandPalette.figureFar : StrandPalette.figureNear }

    private func strength(_ m: FigureMuscle) -> Double { primary.contains(m) ? 1 : secondary.contains(m) ? 0.38 : 0 }

    /// A muscle drawn inside a limb: a slim taper shifted to one side of the bone.
    private func muscle(_ g: inout GraphicsContext, _ which: FigureMuscle, _ a: CGPoint, _ b: CGPoint,
                        from: Double, to: Double, side: Double, width: Double, far: Bool = false) {
        let level = strength(which)
        guard level > 0 else { return }
        let f = frame(a, b)
        func shifted(_ t: Double) -> CGPoint {
            let p = along(a, b, t)
            return CGPoint(x: p.x + f.n.x * side, y: p.y + f.n.y * side)
        }
        fill(&g, taper(shifted(from), shifted(to), width * 0.55, width * 0.4, bulge: width * 0.45),
             StrandPalette.figureMuscle.opacity(level * (far ? 0.5 : 1)))
    }

    private func leg(_ g: inout GraphicsContext, hip: CGPoint, foot: CGPoint, toe: Double?, far: Bool, bend: Double) {
        let s = solve(hip, foot, Self.thigh, Self.shin, bend: bend)
        let shin = frame(s.mid, s.end)
        let planted = s.end.y < 0.11 && abs(pose.lean) < 70 || motion.front
        let angle = toe.map { $0 * .pi / 180 } ?? (planted ? 0 : atan2(shin.n.y, shin.n.x))
        let ankle = s.end
        let tip = motion.front
            ? CGPoint(x: ankle.x + (far ? -0.05 : 0.05), y: ankle.y - 0.03)
            : CGPoint(x: ankle.x + cos(angle) * 0.15, y: ankle.y + sin(angle) * 0.15 - (planted && toe == nil ? 0.015 : 0))
        fill(&g, taper(ankle, tip, 0.036, 0.024), body(far))
        fill(&g, taper(s.mid, ankle, 0.054, 0.033, bulge: 0.012), body(far))
        fill(&g, taper(hip, s.mid, 0.086, 0.055, bulge: 0.008), body(far))
        muscle(&g, .quads, hip, s.mid, from: 0.16, to: 0.86, side: motion.front ? 0 : 0.032, width: 0.052, far: far)
        muscle(&g, .hamstrings, hip, s.mid, from: 0.24, to: 0.88, side: motion.front ? 0 : -0.036, width: 0.046, far: far)
        muscle(&g, .calves, s.mid, ankle, from: 0.10, to: 0.52, side: motion.front ? 0 : -0.024, width: 0.044, far: far)
        muscle(&g, .hips, hip, s.mid, from: 0.02, to: 0.24, side: motion.front ? (far ? -0.05 : 0.05) : 0, width: 0.05, far: far)
    }

    private func arm(_ g: inout GraphicsContext, shoulder: CGPoint, hand: CGPoint, far: Bool, bend: Double) -> CGPoint {
        let s = solve(shoulder, hand, Self.upperArm, Self.foreArm, bend: bend)
        fill(&g, taper(shoulder, s.mid, 0.052, 0.038, bulge: 0.007), body(far))
        fill(&g, taper(s.mid, s.end, 0.039, 0.024, bulge: 0.005), body(far))
        fill(&g, taper(s.end, s.end, 0.031, 0.031), body(far))
        let out = motion.front ? 0.0 : 1.0
        muscle(&g, .biceps, shoulder, s.mid, from: 0.28, to: 0.86, side: 0.020 * out, width: 0.036, far: far)
        muscle(&g, .triceps, shoulder, s.mid, from: 0.22, to: 0.88, side: -0.021 * out, width: 0.037, far: far)
        muscle(&g, .forearms, s.mid, s.end, from: 0.08, to: 0.6, side: 0, width: 0.036, far: far)
        muscle(&g, .shoulders, shoulder, s.mid, from: 0.0, to: 0.16, side: 0, width: 0.056, far: far)
        return s.end
    }

    func draw(in g: inout GraphicsContext) {
        let rad = pose.lean * .pi / 180
        let up = CGPoint(x: sin(rad), y: cos(rad))
        func onTrunk(_ t: Double) -> CGPoint { CGPoint(x: pose.hip.x + up.x * t, y: pose.hip.y + up.y * t) }
        let neck = onTrunk(Self.trunk), shoulder = onTrunk(Self.shoulderAt)
        let side = CGPoint(x: up.y, y: -up.x)   // toward the front of a figure facing right
        func shift(_ p: CGPoint, _ d: Double) -> CGPoint { CGPoint(x: p.x + side.x * d, y: p.y + side.y * d) }

        drawBackdrop(&g)

        let front = motion.front
        let shoulderNear = front ? shift(shoulder, 0.155) : shoulder
        let shoulderFar = front ? shift(shoulder, -0.155) : shift(shoulder, 0.02)
        let hipNear = front ? shift(pose.hip, 0.085) : pose.hip
        let hipFar = front ? shift(pose.hip, -0.085) : shift(pose.hip, 0.015)

        // Far side first, then the trunk, then the near side: the painter's order of a body seen from its right.
        leg(&g, hip: hipFar, foot: pose.footFar, toe: pose.toeFar, far: !front, bend: front ? -0.35 : 1)
        let handFar = arm(&g, shoulder: shoulderFar, hand: pose.handFar, far: !front, bend: front ? 1 : -1)
        drawWeights(&g, near: false, hand: handFar, elbowShoulder: shoulderFar)

        // Head and neck
        let headUp = max(-1, min(1, up.y))
        let headTilt = rad * 0.92
        let head = CGPoint(x: neck.x + sin(headTilt) * 0.155 + (front ? 0 : 0.012 * headUp), y: neck.y + cos(headTilt) * 0.155)
        fill(&g, taper(onTrunk(Self.trunk - 0.03), along(neck, head, 0.6), 0.050, 0.043), body(false))
        muscle(&g, .neck, neck, head, from: -0.1, to: 0.35, side: 0, width: 0.05)
        var skull = Path(ellipseIn: CGRect(x: -0.088 * scale, y: -0.112 * scale, width: 0.176 * scale, height: 0.224 * scale))
        skull = skull.applying(CGAffineTransform(rotationAngle: headTilt))
        let headAt = at(head)
        fill(&g, skull.applying(CGAffineTransform(translationX: headAt.x, y: headAt.y)), body(false))

        // Trunk: pelvis, waist, ribcage
        let wide = front ? 1.45 : 1.0
        fill(&g, taper(pose.hip, onTrunk(0.22), 0.098 * (front ? 1.25 : 1), 0.084 * (front ? 1.3 : 1)), body(false))
        fill(&g, taper(onTrunk(0.20), onTrunk(0.40), 0.086 * (front ? 1.3 : 1), 0.108 * wide, bulge: 0.012), body(false))
        if front { fill(&g, taper(shoulderFar, shoulderNear, 0.060, 0.060), body(false)) }
        fill(&g, taper(onTrunk(0.38), onTrunk(0.455), 0.112 * (front ? 1.2 : 1), 0.068), body(false))

        // The trunk's front is the right-hand side of hip → neck, so front muscles take a negative offset.
        let hip = pose.hip
        if front {
            muscle(&g, .chest, shoulderFar, shoulderNear, from: 0.16, to: 0.84, side: -0.05, width: 0.08)
            muscle(&g, .abs, hip, neck, from: 0.16, to: 0.6, side: 0, width: 0.085)
            muscle(&g, .obliques, hip, neck, from: 0.2, to: 0.56, side: 0.085, width: 0.04)
            muscle(&g, .obliques, hip, neck, from: 0.2, to: 0.56, side: -0.085, width: 0.04)
        } else {
            muscle(&g, .abs, hip, neck, from: 0.12, to: 0.62, side: -0.055, width: 0.050)
            muscle(&g, .obliques, hip, neck, from: 0.16, to: 0.52, side: -0.005, width: 0.058)
            muscle(&g, .chest, hip, neck, from: 0.64, to: 0.86, side: -0.060, width: 0.062)
            muscle(&g, .lowerBack, hip, neck, from: 0.12, to: 0.42, side: 0.058, width: 0.044)
            muscle(&g, .lats, hip, neck, from: 0.40, to: 0.78, side: 0.050, width: 0.066)
            muscle(&g, .upperBack, hip, neck, from: 0.68, to: 0.92, side: 0.070, width: 0.058)
        }

        leg(&g, hip: hipNear, foot: pose.footNear, toe: pose.toeNear, far: false, bend: front ? 0.35 : 1)
        if strength(.glutes) > 0, !front {
            let c = shift(onTrunk(0.0), -0.038)
            fill(&g, taper(c, CGPoint(x: c.x + up.x * 0.05, y: c.y + up.y * 0.05), 0.064, 0.05),
                 StrandPalette.figureMuscle.opacity(strength(.glutes)))
        }
        if motion.props.contains(where: { if case .dumbbellOnHips = $0 { return true }; return false }) {
            dumbbell(&g, at: shift(pose.hip, 0.15), along: nil)
        }
        let handNear = arm(&g, shoulder: shoulderNear, hand: pose.handNear, far: false, bend: -1)
        drawWeights(&g, near: true, hand: handNear, elbowShoulder: shoulderNear)
    }

    // MARK: Props

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        var p = Path()
        p.move(to: at(a))
        p.addLine(to: at(b))
        return p
    }

    private func drawBackdrop(_ g: inout GraphicsContext) {
        let tone = StrandPalette.figureProp
        let left = midX - size.width / scale * 0.42, right = midX + size.width / scale * 0.42
        g.stroke(line(CGPoint(x: left, y: 0), CGPoint(x: right, y: 0)), with: .color(tone.opacity(0.7)),
                 style: StrokeStyle(lineWidth: max(1.5, 0.014 * scale), lineCap: .round))
        for prop in motion.props {
            switch prop {
            case .wallBars(let x):
                // Seen from the side: one upright, with the rungs as round ends in front of it.
                let toward = pose.hip.x > x ? 1.0 : -1.0
                g.stroke(line(CGPoint(x: x - toward * 0.07, y: 0), CGPoint(x: x - toward * 0.07, y: 2.36)),
                         with: .color(tone.opacity(0.75)), style: StrokeStyle(lineWidth: 0.065 * scale, lineCap: .round))
                for i in 0..<16 {
                    let c = at(CGPoint(x: x, y: 0.15 + Double(i) * 0.145)), r = 0.021 * scale
                    g.stroke(line(CGPoint(x: x - toward * 0.07, y: 0.15 + Double(i) * 0.145), CGPoint(x: x, y: 0.15 + Double(i) * 0.145)),
                             with: .color(tone), lineWidth: 0.014 * scale)
                    g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(tone))
                }
            case .bench(let x0, let x1, let h):
                g.stroke(line(CGPoint(x: x0 + 0.12, y: h - 0.05), CGPoint(x: x0 + 0.12, y: 0.01)), with: .color(tone.opacity(0.75)), lineWidth: 0.035 * scale)
                g.stroke(line(CGPoint(x: x1 - 0.12, y: h - 0.05), CGPoint(x: x1 - 0.12, y: 0.01)), with: .color(tone.opacity(0.75)), lineWidth: 0.035 * scale)
                g.stroke(line(CGPoint(x: x0, y: h - 0.04), CGPoint(x: x1, y: h - 0.04)), with: .color(tone),
                         style: StrokeStyle(lineWidth: 0.075 * scale, lineCap: .round))
            case .wall(let x):
                g.stroke(line(CGPoint(x: x, y: 0), CGPoint(x: x, y: 1.7)), with: .color(tone), lineWidth: 0.05 * scale)
            case .band(let x, let y):
                g.stroke(line(CGPoint(x: x, y: y), pose.handNear), with: .color(StrandPalette.figureWeight),
                         style: StrokeStyle(lineWidth: 0.018 * scale, lineCap: .round))
                g.stroke(line(CGPoint(x: x, y: 0), CGPoint(x: x, y: max(y + 0.2, 1.6))), with: .color(tone), lineWidth: 0.05 * scale)
            case .mat(let x0, let x1):
                g.stroke(line(CGPoint(x: x0, y: 0.012), CGPoint(x: x1, y: 0.012)), with: .color(tone),
                         style: StrokeStyle(lineWidth: 0.045 * scale, lineCap: .round))
            case .bike: drawBike(&g)
            case .bandAroundAnkles:
                strap(&g, pose.footNear, pose.footFar, StrandPalette.figureWeight)
            case .dumbbells, .dumbbellsAlong, .oneDumbbell, .oneDumbbellAlong, .kettlebell, .dumbbellOnHips,
                 .bandFromFloor, .bandBetweenHands, .rings, .abWheel, .pushUpBars:
                break
            }
        }
    }

    private func strap(_ g: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: Color) {
        g.stroke(line(a, b), with: .color(color), style: StrokeStyle(lineWidth: 0.018 * scale, lineCap: .round))
    }

    private func circle(_ p: CGPoint, _ radius: Double) -> Path {
        let c = at(p), r = radius * scale
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    /// Behind the rider: wheels, frame, bar and the two cranks, which follow the feet.
    private func drawBike(_ g: inout GraphicsContext) {
        let tone = StrandPalette.figureProp, dark = StrandPalette.figureWeight
        let tube = StrokeStyle(lineWidth: 0.034 * scale, lineCap: .round, lineJoin: .round)
        for hub in [BikeShape.rear, BikeShape.front] {
            g.stroke(circle(hub, BikeShape.wheel - 0.02), with: .color(dark), lineWidth: 0.04 * scale)
            g.fill(circle(hub, 0.03), with: .color(dark))
        }
        let seat = along(BikeShape.bottom, BikeShape.saddle, 0.82)
        for (a, b) in [(BikeShape.rear, BikeShape.bottom), (BikeShape.rear, seat), (BikeShape.bottom, seat),
                       (seat, BikeShape.head), (BikeShape.bottom, BikeShape.head), (BikeShape.head, BikeShape.front)] {
            g.stroke(line(a, b), with: .color(tone), style: tube)
        }
        g.stroke(line(seat, BikeShape.saddle), with: .color(dark), style: tube)
        g.stroke(line(CGPoint(x: BikeShape.saddle.x - 0.11, y: BikeShape.saddle.y), CGPoint(x: BikeShape.saddle.x + 0.12, y: BikeShape.saddle.y)),
                 with: .color(dark), style: tube)
        g.stroke(line(BikeShape.head, BikeShape.bar), with: .color(dark), style: tube)
        g.stroke(circle(BikeShape.bottom, 0.075), with: .color(dark), lineWidth: 0.022 * scale)
        for foot in [pose.footFar, pose.footNear] {
            g.stroke(line(BikeShape.bottom, CGPoint(x: foot.x, y: foot.y - BikeShape.ankle)), with: .color(dark),
                     style: StrokeStyle(lineWidth: 0.026 * scale, lineCap: .round))
        }
    }

    private func drawWeights(_ g: inout GraphicsContext, near: Bool, hand: CGPoint, elbowShoulder: CGPoint) {
        for prop in motion.props {
            switch prop {
            case .dumbbells: dumbbell(&g, at: hand, along: nil)
            case .dumbbellsAlong: dumbbell(&g, at: hand, along: 0)
            case .oneDumbbell where near: dumbbell(&g, at: hand, along: nil)
            case .oneDumbbellAlong where near: dumbbell(&g, at: hand, along: 0)
            case .bandFromFloor:
                strap(&g, CGPoint(x: near ? pose.footNear.x + 0.05 : pose.footFar.x + 0.05, y: 0.02), hand, StrandPalette.figureWeight)
            case .bandBetweenHands where near: strap(&g, pose.handFar, hand, StrandPalette.figureWeight)
            case .rings(let x):
                // The hand holds the lower edge of the ring; the strap runs on to the hook in the ceiling.
                let hook = CGPoint(x: x, y: 2.7), f = frame(hand, hook), r = 0.085
                strap(&g, CGPoint(x: hand.x + f.d.x * 2 * r, y: hand.y + f.d.y * 2 * r), hook,
                      StrandPalette.figureWeight.opacity(near ? 1 : 0.55))
                g.stroke(circle(CGPoint(x: hand.x + f.d.x * r, y: hand.y + f.d.y * r), r), with: .color(StrandPalette.figureProp),
                         lineWidth: 0.03 * scale)
            case .abWheel where near:
                g.fill(circle(hand, 0.10), with: .color(StrandPalette.figureWeight))
                g.fill(circle(hand, 0.03), with: .color(StrandPalette.figureProp))
            case .pushUpBars:
                let y = hand.y - 0.02
                g.stroke(line(CGPoint(x: hand.x - 0.09, y: y), CGPoint(x: hand.x + 0.09, y: y)), with: .color(StrandPalette.figureWeight),
                         style: StrokeStyle(lineWidth: 0.034 * scale, lineCap: .round))
                for s in [-0.07, 0.07] {
                    g.stroke(line(CGPoint(x: hand.x + s, y: y), CGPoint(x: hand.x + s * 1.3, y: 0.015)), with: .color(StrandPalette.figureWeight),
                             style: StrokeStyle(lineWidth: 0.024 * scale, lineCap: .round))
                }
            case .kettlebell where near:
                let f = frame(elbowShoulder, hand)
                let c = at(CGPoint(x: hand.x + f.d.x * 0.12, y: hand.y + f.d.y * 0.12)), r = 0.085 * scale
                g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(StrandPalette.figureWeight))
            default: break
            }
        }
    }

    /// End-on (a plate) when `along` is nil, else side-on at that angle.
    private func dumbbell(_ g: inout GraphicsContext, at p: CGPoint, along: Double?) {
        let c = at(p), tone = StrandPalette.figureWeight
        if along == nil {
            let r = 0.066 * scale
            g.fill(Path(roundedRect: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), cornerRadius: r * 0.62), with: .color(tone))
            g.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.28, y: c.y - r * 0.28, width: r * 0.56, height: r * 0.56)), with: .color(StrandPalette.figureProp))
        } else {
            g.stroke(line(CGPoint(x: p.x - 0.13, y: p.y), CGPoint(x: p.x + 0.13, y: p.y)), with: .color(tone), lineWidth: 0.026 * scale)
            for s in [-1.0, 1.0] {
                let w = 0.062 * scale, h = 0.118 * scale
                g.fill(Path(roundedRect: CGRect(x: c.x + s * 0.115 * scale - w / 2, y: c.y - h / 2, width: w, height: h), cornerRadius: w * 0.35), with: .color(tone))
            }
        }
    }
}
