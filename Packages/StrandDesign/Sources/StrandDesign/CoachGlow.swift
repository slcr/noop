import SwiftUI

/// Who the coach is. Sets its body, face and colours here, and the tone of its replies in the app.
public enum CoachPersonality: String, CaseIterable, Sendable {
    case analyst, protector, friend, commander

    public static let storageKey = "coach.personality"
    public static let standard = CoachPersonality.friend

    /// The nine mesh colours, row by row: the main colour on top, a second one rising from below. The fifth is the middle, where the white eyes sit, so it stays deep.
    var mesh: [Color] {
        let hex: [String] = switch self {
        case .analyst: ["#DFFBF3", "#8FF0D8", "#2FD3C0", "#A6F5C8", "#10B5B0", "#A5F04A", "#2F6BFF", "#3E8BFF", "#6FE3F0"]
        case .protector: ["#FFF6DA", "#FFE08A", "#FFC23D", "#FFD36B", "#FF9A1F", "#FFE23C", "#FF3F8E", "#FF6B8F", "#FFB08A"]
        case .friend: ["#EAF0FF", "#7CC4FF", "#8F8BFF", "#FFD0E6", "#8A6BFF", "#FFB07A", "#4F86FF", "#FF86C2", "#B79BFF"]
        case .commander: ["#FFE9DC", "#FFB199", "#FF6B5E", "#FF9A7A", "#F5333F", "#FFB347", "#8A1FD6", "#D61FA0", "#FF8A7A"]
        }
        return hex.map { Color(hex: $0) }
    }

    /// The colour a page takes on around this coach.
    public var tint: Color { mesh[2] }

    /// The light that turns round the avatar while it thinks.
    var ring: [Color] {
        let c = mesh
        return [c[5], c[2], c[1].opacity(0.2), c[4], c[5].opacity(0.3), c[5]]
    }
}

/// A living glow: a colour mesh that drifts slowly under light wisps and a fine grain, quicker while `busy`.
/// `moving` off (or a quiet-motion setting) draws one resting frame with no timeline behind it.
struct CoachGlow: View {
    let personality: CoachPersonality
    var busy = false
    var moving = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    /// Where the drift was when its speed last changed, so a change of pace never jumps.
    @State private var since = Date()
    @State private var drifted = 0.0

    var body: some View {
        GeometryReader { geo in
            // A square big enough to turn inside the body without its corners showing.
            let side = hypot(geo.size.width, geo.size.height)
            Group {
                if moving && !motion.poseStill(reduceMotion) {
                    // The resting drift moves about a point per frame at 8 fps; this runs on every tab.
                    TimelineView(.animation(minimumInterval: busy ? 1.0 / 30 : 1.0 / 8)) { context in
                        mesh(drift(at: context.date, busy: busy))
                    }
                } else {
                    mesh(drifted)
                }
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            if let grain = Self.grain {
                Image(decorative: grain, scale: 2)
                    .resizable(resizingMode: .tile)
                    // A leaning body reaches past the frame.
                    .padding(-geo.size.width * 0.25)
                    .blendMode(.overlay)
                    .opacity(0.2)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: busy) { now in
            drifted = drift(at: Date(), busy: !now)
            since = Date()
        }
    }

    private func drift(at date: Date, busy: Bool) -> Double {
        drifted + max(0, date.timeIntervalSince(since)) * (busy ? 2.6 : 0.45)
    }

    @ViewBuilder private func mesh(_ t: Double) -> some View {
        if #available(iOS 18.0, macOS 15.0, watchOS 11.0, *) {
            ZStack {
                MeshGradient(width: 3, height: 3, points: Self.points(t), colors: personality.mesh)
                    .rotationEffect(.radians(t * 0.25))
                // Light wisps over it, turning the other way.
                MeshGradient(width: 3, height: 3, points: Self.points(t * 1.3 + 2), colors: Self.wisps)
                    .rotationEffect(.radians(-t * 0.4))
                    .blendMode(.screen)
            }
        } else {
            AngularGradient(colors: personality.mesh + [personality.mesh[0]], center: .center)
                .blur(radius: 8)
                .rotationEffect(.radians(t * 0.25))
        }
    }

    private static let wisps: [Color] = [
        .clear, .white.opacity(0.3), .clear,
        .white.opacity(0.2), .clear, .white.opacity(0.22),
        .clear, .white.opacity(0.16), .clear
    ]

    /// The corners stay, the edges slide along their side and the middle wanders.
    private static func points(_ t: Double) -> [SIMD2<Float>] {
        func w(_ phase: Double, _ amount: Double = 0.24) -> Float { 0.5 + Float(sin(t + phase) * amount) }
        return [
            [0, 0], [w(0.0), 0], [1, 0],
            [0, w(1.3)], [w(2.1, 0.3), w(3.4, 0.3)], [1, w(4.2)],
            [0, 1], [w(5.0), 1], [1, 1]
        ]
    }

    /// One tile of noise: grey specks of every lightness, some see-through.
    private static let grain: CGImage? = {
        let side = 96
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = UInt8.random(in: 90...255)
            let grey = UInt8(Int(UInt8.random(in: 0...255)) * Int(alpha) / 255)
            pixels[i] = grey
            pixels[i + 1] = grey
            pixels[i + 2] = grey
            pixels[i + 3] = alpha
        }
        return pixels.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }()
}
