import SwiftUI

/// The three lights travel through hue space independently. Keep angles unwrapped
/// across red (360°) so the morning rose stays saturated on its way to apricot.
struct OrbitHues: Equatable {
    let center, right, left: Double

    private static let night = OrbitHues(center: 266, right: 295, left: 224)
    private static let stops: [(hour: Double, hues: OrbitHues)] = [
        (0, night), (5, night),
        (7, .init(center: 342, right: 288, left: 382)),
        (10, .init(center: 374, right: 298, left: 429)),
        (13, .init(center: 246, right: 282, left: 537)),
        (16, .init(center: 250, right: 300, left: 556)),
        (18.5, .init(center: 383, right: 336, left: 407)),
        (21, .init(center: 307, right: 268, left: 278)),
        (24, night)
    ]

    static func at(hour: Double) -> Self {
        guard let i = stops.firstIndex(where: { $0.hour > hour }), i > 0 else { return night }
        let a = stops[i - 1], b = stops[i]
        let t = (hour - a.hour) / (b.hour - a.hour)
        func mix(_ key: KeyPath<Self, Double>) -> Double {
            let start = a.hues[keyPath: key]
            return start + t * (b.hues[keyPath: key] - start)
        }
        return Self(center: mix(\.center), right: mix(\.right), left: mix(\.left))
    }
}

/// A header-only wash over the day sky. Only the outer pair rotates, leaving
/// the centre stable behind the date and the greeting.
public struct OrbitSky: View {
    private let hour: Double
    private let ready: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var turning = false

    public init(hour: Double, ready: Bool) {
        self.hour = hour
        self.ready = ready
    }

    public var body: some View {
        let moving = ready && scenePhase == .active && !motion.poseStill(reduceMotion)
        let hues = OrbitHues.at(hour: hour)
        let dark = scheme == .dark
        let left = Color.oklch(dark ? 0.48 : 0.85, 0.13, hues.left)
        let right = Color.oklch(dark ? 0.42 : 0.73, 0.16, hues.right)
        let center = Color.oklch(dark ? 0.46 : 0.77, 0.15, hues.center)
        GeometryReader { geo in
            let width = geo.size.width
            let height = min(geo.size.height, min(width, 460))
            ZStack {
                center.opacity(0.38)
                HStack(spacing: -0.3 * width) {
                    spot(left)
                    spot(right)
                }
                .frame(width: width * 1.9, height: width * 1.1)
                .rotationEffect(.degrees(turning ? 345 : -15))
                .position(x: width / 2, y: height * 0.36)
                spot(center)
                    .frame(width: width * 1.05, height: height * 1.05)
                    .position(x: width / 2, y: height * 0.25)
            }
            .frame(width: width, height: height)
            .clipped()
            .mask(LinearGradient(stops: [
                .init(color: .white.opacity(0.9), location: 0.13),
                .init(color: .white.opacity(0.62), location: 0.45),
                .init(color: .clear, location: 0.89)
            ], startPoint: .top, endPoint: .bottom))
        }
        .task(id: moving) { setMotion(moving) }
        .onDisappear { setMotion(false) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func spot(_ color: Color) -> some View {
        EllipticalGradient(colors: [color, color.opacity(0.92), color.opacity(0.45), color.opacity(0)],
                           center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
    }

    private func setMotion(_ enabled: Bool) {
        withAnimation(enabled ? .linear(duration: 24).repeatForever(autoreverses: false) : nil) {
            turning = enabled
        }
    }
}

/// Three soft ripples travel out from behind the Energy disc.
public struct EnergyEcho: View {
    private let diameter: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var motion = NoopMotionState.shared

    public init(diameter: CGFloat) {
        self.diameter = diameter
    }

    public var body: some View {
        if scenePhase == .active && !motion.poseStill(reduceMotion) {
            ZStack {
                ForEach(0..<3) { index in
                    EchoRipple(diameter: diameter, delay: Double(index) * 0.47)
                }
            }
            .frame(width: diameter * 4, height: diameter * 4)
            .opacity(scheme == .dark ? 0.16 : 0.47)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct EchoRipple: View {
    let diameter: CGFloat
    let delay: Double
    @State private var expanded = false
    @State private var visible = false

    // A feathered stroke with a wider halo, drawn once and scaled with the wave.
    // The bright edge starts at 54% of the disc radius, fully hidden by the plate.
    private static let edge = Gradient(stops: [
        .init(color: .clear, location: 0.78),
        .init(color: .white.opacity(0.10), location: 0.86),
        .init(color: .white.opacity(0.22), location: 0.886),
        .init(color: .white.opacity(0.68), location: 0.90),
        .init(color: .white.opacity(0.22), location: 0.914),
        .init(color: .white.opacity(0.10), location: 0.94),
        .init(color: .clear, location: 1)
    ])

    var body: some View {
        RadialGradient(gradient: Self.edge, center: .center, startRadius: 0, endRadius: diameter * 2)
            .scaleEffect(expanded ? 1 : 0.15)
            .opacity(visible ? 1 : 0)
            .task {
                do {
                    try await Task.sleep(for: .seconds(delay))
                    while !Task.isCancelled {
                        withAnimation(.timingCurve(0.27, 0.42, 0.45, 1, duration: 4.65)) { expanded = true }
                        withAnimation(.easeInOut(duration: 0.55)) { visible = true }
                        // Reach full brightness as the ripple clears the rim.
                        try await Task.sleep(for: .seconds(0.55))
                        withAnimation(.easeInOut(duration: 3.85)) { visible = false }
                        try await Task.sleep(for: .seconds(4.45))
                        expanded = false
                        try await Task.sleep(for: .seconds(1.2))
                    }
                } catch { /* The effect left the screen or motion was disabled. */ }
            }
    }
}
