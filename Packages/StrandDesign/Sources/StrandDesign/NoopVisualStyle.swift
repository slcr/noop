import SwiftUI

// MARK: - NOOP visual foundation
//
// These tokens describe the visual treatment used by NOOP's existing views. They deliberately
// contain no navigation, state, or domain semantics: screens keep their current hierarchy and data
// bindings, while cards, gauges, typography, and chrome share one maintainable source of truth.

public enum NoopVisualStyle {
    // Cool paper in light mode, deep blue in dark mode.
    public static let canvas = Color(light: "#F8F8FC", dark: "#151A2B")
    public static let surface = Color(light: "#FFFFFF", dark: "#222A43")
    public static let surfaceTop = Color(light: "#FFFFFF", dark: "#28314B")
    public static let surfaceBottom = Color(light: "#FAFAFE", dark: "#20283F")
    public static let inset = Color(light: "#EDEEF6", dark: "#191F34")

    public static let border = Color(light: "#D8DAE0", dark: "#373A44")
    public static let borderHighlight = Color(light: "#FFFFFF", dark: "#4B4E59")
    public static let divider = Color(light: "#E4E5E9", dark: "#383A43")

    public static let primaryText = Color(light: "#17181C", dark: "#F7F7FA")
    public static let secondaryText = Color(light: "#555861", dark: "#C3C4CA")
    public static let tertiaryText = Color(light: "#7D808A", dark: "#7D7F88")

    public static let mint = Color(light: "#01924A", dark: "#2BE58F")
    public static let mintDeep = Color(light: "#01A84D", dark: "#00C97B")
    public static let mintGlow = Color(light: "#00DCC0", dark: "#54E6BD")

    public static let activityRing = ScoreRamp.effort.tip
    public static let sleepRing = ScoreRamp.rest.tip
    public static let breathingRing = ScoreRamp.recovery.tip
    public static let hrvRing = sleepRing
    public static let restingHeartRing = activityRing
    public static let movement = Color(light: "#00BBA7", dark: "#40EBD6")
    // Navigation and icon hues, at least 3:1 against the light surface.
    public static let iconRed = Color(light: "#EB0359", dark: "#FF5C80")
    public static let iconOrange = Color(light: "#F26200", dark: "#FF9142")
    public static let iconGreen = Color(light: "#01A84D", dark: "#2BE58F")
    public static let iconCyan = Color(light: "#0399CA", dark: "#34BEF2")
    public static let iconBlue = Color(light: "#2F75FF", dark: "#6FA0FF")
    public static let iconViolet = Color(light: "#6B40EE", dark: "#A78BFF")
    public static let iconPink = Color(light: "#E0369A", dark: "#FF7AC2")

    /// The wearer's own chat messages, under white text in both appearances.
    public static let chatBubble = LinearGradient(colors: [Color(hex: "#3F82FF"), Color(hex: "#2466F0")],
                                                  startPoint: .top, endPoint: .bottom)

    public static let shadow = Color(light: "#33365C", dark: "#000314")

    public static func chargeRing(_ score: Double?) -> Color {
        ScoreRamp.charge(score).tip
    }

    public static let scoreDiameter: CGFloat = 92
    public static let scoreStroke: CGFloat = 8
    /// The open Today hero: rings sit on the scene rather than inside a card, so they read larger.
    public static let floatingScoreDiameter: CGFloat = 96
    public static let floatingScoreStroke: CGFloat = 8
    /// The same plate as a metric detail screen's hero.
    public static let floatingScoreDiameterProminent: CGFloat = 172
    /// How far a detail hero's photo reaches above the ring, so it fills the screen top edge to edge.
    public static let scoreBackdropTopReach: CGFloat = 240

    public static let cardRadius: CGFloat = 19
    public static let compactRadius: CGFloat = 16
    public static let pillRadius: CGFloat = 999
    public static let pagePadding: CGFloat = 16
    public static let cardPadding: CGFloat = 16
    public static let itemGap: CGFloat = 12
    public static let sectionGap: CGFloat = 26
}

/// OKLCH ramps converted to sRGB. Vary lightness and chroma with hue to stay
/// inside gamut, from a luminous start through the midtone to a saturated tip.
public struct ScoreRamp {
    public let colors: [Color]
    public var tip: Color { colors[colors.count - 1] }

    public init(tint: Color) {
        colors = [tint.opacity(0.55), tint]
    }

    private init(_ start: String, _ middle: String, _ end: String) {
        colors = [Color(hex: start), Color(hex: middle), Color(hex: end)]
    }

    // (L, C, h) • .927 .110 94 → .824 .164 78 → .712 .191 45
    public static let effort = ScoreRamp("#FFE68F", "#FFB624", "#FF7221")
    // .948 .208 111 → .892 .233 128 → .705 .235 143
    public static let recovery = ScoreRamp("#F5F903", "#AEF602", "#04C217")
    // .850 .076 252 → .706 .153 272 → .533 .242 286
    public static let rest = ScoreRamp("#AAD2FF", "#8098FF", "#6B40EE")

    public static func charge(_ score: Double?) -> ScoreRamp {
        guard let score else { return recovery }
        if StrandPalette.isClassic { return ScoreRamp(tint: StrandPalette.recoveryColor(score)) }
        switch score {
        case ..<25: return ScoreRamp("#FFBA8C", "#FF7357", "#FF3765")
        case ..<50: return effort
        case ..<70: return ScoreRamp("#FFF400", "#C6F600", "#36C600")
        default: return recovery
        }
    }
}

/// Shared card/panel treatment: a solid surface on iOS, gradient and soft elevation elsewhere.
/// `tint` is intentionally faint so metric identity never turns the whole card into a coloured tile.
public struct NoopPanelSurface: View {
    public var tint: Color?
    public var cornerRadius: CGFloat
    public var elevated: Bool
    public var surfaceOpacity: Double
    #if !os(iOS)
    @Environment(\.colorScheme) private var scheme
    #endif

    public init(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) {
        self.tint = tint
        self.cornerRadius = cornerRadius
        self.elevated = elevated
        self.surfaceOpacity = surfaceOpacity
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(iOS)
        shape.fill(NoopVisualStyle.surface)
            .overlay(shape.strokeBorder(NoopVisualStyle.borderHighlight.opacity(0.38), lineWidth: 0.6))
            .shadow(color: NoopVisualStyle.shadow.opacity(elevated ? 0.10 : 0.065),
                    radius: elevated ? 10 : 6, y: elevated ? 5 : 3)
            .opacity(surfaceOpacity)
        #else
        shape
            .fill(
                LinearGradient(
                    colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                if let tint {
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.055), tint.opacity(0.012), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [NoopVisualStyle.borderHighlight.opacity(0.72), NoopVisualStyle.border.opacity(0.52)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .shadow(
                color: scheme == .dark ? .black.opacity(elevated ? 0.34 : 0.18) : .black.opacity(0.10),
                radius: elevated ? 18 : 9,
                x: 0,
                y: elevated ? 10 : 5
            )
            .opacity(surfaceOpacity)
        #endif
    }
}

/// Shared edge-to-edge chrome for sheet and split-view headers. Unlike a card it has no
/// rounded outline or elevation, but it uses the same top-lit surface ramp and divider token.
public struct NoopChromeSurface: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(NoopVisualStyle.divider)
                .frame(height: 0.5)
        }
    }
}

public extension View {
    func noopPanel(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) -> some View {
        background {
            NoopPanelSurface(
                tint: tint,
                cornerRadius: cornerRadius,
                elevated: elevated,
                surfaceOpacity: surfaceOpacity
            )
        }
    }
}

/// Two soft edge highlights over the time-of-day sky. Fade out above the
/// shortest sky band so the canvas stays continuous when scrolling.
public struct DashboardLight: View {
    public init() {}

    public var body: some View {
        ZStack {
            RadialGradient(colors: [Color(light: "#FFC6DC", dark: "#854161").opacity(0.52), .clear],
                           center: .leading, startRadius: 0, endRadius: 200)
            RadialGradient(colors: [Color(light: "#9DE8F6", dark: "#266985").opacity(0.56), .clear],
                           center: .trailing, startRadius: 0, endRadius: 200)
        }
        .frame(height: 300)
        .mask(LinearGradient(colors: [.clear, .white, .white, .clear],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Keep glass on the controls above the content. The fallback stays opaque
/// when Reduce Transparency is enabled, including on earlier systems.
public extension View {
    func dashboardGlass<S: Shape>(in shape: S) -> some View {
        modifier(DashboardGlass(shape: shape))
    }

    @ViewBuilder
    func dashboardGlassGroup(spacing: CGFloat) -> some View {
        #if os(iOS) || os(macOS)
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

private struct DashboardGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS) || os(macOS)
        if opaque {
            content.background(NoopVisualStyle.surface, in: shape)
        } else if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
        #else
        content.background(NoopVisualStyle.surface, in: shape)
        #endif
    }
}

/// Static edge light under the expandable daily summary.
public struct SummarySurface: View {
    public init() {}

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoopVisualStyle.cardRadius, style: .continuous)
        let glow = LinearGradient(colors: [Color(hex: "#FF81B3"), Color(hex: "#6BD9FF"),
                                            Color(hex: "#AC90FF"), Color(hex: "#FFDC76")],
                                  startPoint: .leading, endPoint: .trailing)
        shape.fill(glow).opacity(0.38).blur(radius: 9)
            .overlay(shape.fill(NoopVisualStyle.surface))
            .overlay(shape.strokeBorder(glow.opacity(0.25), lineWidth: 0.7))
    }
}
