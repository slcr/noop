import SwiftUI
import StrandDesign

/// Fire round a disc of `size`, drawn behind it. A longer streak burns higher and throws sparks. It takes no room
/// in the layout: the flames reach over whatever is above.
struct StreakFire: View {
    let streak: Int
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var visible = true

    /// A few days are only an ember; from here on it burns.
    static let burnsFrom = 5
    private static let fullAt = 60.0

    /// 0 on the first burning day, 1 from day 60, growing ever slower. Nil while it does not burn.
    static func strength(_ streak: Int) -> Double? {
        guard streak >= burnsFrom else { return nil }
        return min(1, log(Double(streak) / Double(burnsFrom)) / log(fullAt / Double(burnsFrom)))
    }

    /// How far the flames rise above the disc.
    static func reach(_ streak: Int, size: CGFloat) -> CGFloat {
        strength(streak).map { size / 2 * (0.5 + 0.45 * $0) } ?? 0
    }

    var body: some View {
        if #available(iOS 17, macOS 14, *), let strength = Self.strength(streak) {
            Group {
                if motion.poseStill(reduceMotion) || !visible {
                    flames(strength, time: 7)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                        // A shader float loses its fine steps when the clock runs into the millions.
                        flames(strength, time: context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
                    }
                }
            }
            .modifier(TracksVisibility(visible: $visible))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @available(iOS 17, macOS 14, *)
    private func flames(_ strength: Double, time: Double) -> some View {
        let radius = size / 2, side = size * 1.8
        let reach = Double(Self.reach(streak, size: size) / radius)
        let above = size * CGFloat(reach + 0.8) / 2
        let colors = ScoreRamp.effort.colors
        return Rectangle()
            .colorEffect(ShaderLibrary.streakFire(
                .float2(side / 2, above + radius), .float(radius), .float(reach),
                .float(time * (1.25 + 0.3 * strength)), .float(strength < 0.15 ? 0 : 0.5 + 0.5 * strength),
                .color(colors[0]), .color(colors[1]), .color(colors[2])))
            .frame(width: side, height: above + size + size * 0.4)
            .offset(y: (size * 0.4 - above) / 2)
            .frame(width: size, height: size)
    }
}

/// Scrolled out of sight, the fire needs no power.
private struct TracksVisibility: ViewModifier {
    @Binding var visible: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) {
            content.onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        } else {
            content
        }
    }
}
