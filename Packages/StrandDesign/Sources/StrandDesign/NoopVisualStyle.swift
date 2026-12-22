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

    /// The coach's messages.
    public static let coachBubble = Color(light: "#E6E2FF", dark: "#2B2850")

    public static let shadow = Color(light: "#33365C", dark: "#000314")
    /// Neutral edge for cards, tiles and controls: a near-invisible ring that only separates a
    /// surface from the canvas (black 5% light, white 8% dark). Paired with `liftShadow`.
    public static let liftHairline = Color(light: "#191C210D", dark: "#FFFFFF14")
    public static let liftHairlineWidth: CGFloat = 0.5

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

    /// A ramp for a tint without one of its own: from a lighter step of the same hue into the tint.
    public init(tint: Color) {
        colors = [tint.rampStart, tint]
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

    public var gradient: Gradient { Gradient(colors: colors) }

    /// Body Age: mint when younger than your age, the Effort ramp when older.
    public static func age(_ tone: AgeTone) -> ScoreRamp {
        switch tone {
        case .younger: return ScoreRamp("#A8FCE1", "#49E9B8", "#2AB88B")
        case .older:   return .effort
        case .neutral: return ScoreRamp(tint: StrandPalette.textSecondary)
        }
    }

    /// The same colour identities as the Today rings, including pinned and expanded charts.
    public static let hrv = rest
    public static let restingHeart = effort
    public static let fitness = rest.tip
    public static let fatigue = effort.tip

    /// The two outer Charge bands also control the Today header's Echo pulse.
    public static let lowChargeThreshold = 25.0
    public static let highChargeThreshold = 70.0

    /// A calendar encodes the score itself, so its legend uses the same bands as the Charge ring.
    public static let chargeBands = [0.0, lowChargeThreshold, 50, highChargeThreshold].map { charge($0).tip }

    enum ChargeBand { case low, moderate, good, high }

    static func chargeBand(_ score: Double?) -> ChargeBand {
        guard let score else { return .high }
        switch score {
        case ..<lowChargeThreshold: return .low
        case ..<50: return .moderate
        case ..<highChargeThreshold: return .good
        default: return .high
        }
    }

    public static func charge(_ score: Double?) -> ScoreRamp {
        switch chargeBand(score) {
        case .low: return ScoreRamp("#FFBA8C", "#FF7357", "#FF3765")
        case .moderate: return effort
        case .good: return ScoreRamp("#FFF400", "#C6F600", "#36C600")
        case .high: return recovery
        }
    }
}

/// Shared card/panel treatment: a solid surface on iOS, gradient and soft elevation elsewhere.
/// `tint` is intentionally faint so metric identity never turns the whole card into a coloured tile.
///
/// Inside a card it draws nothing, so a box can never sit in a box. An `elevated` panel floats above the
/// content, like a chart callout, and always keeps its surface.
public struct NoopPanelSurface: View {
    public var tint: Color?
    public var cornerRadius: CGFloat
    public var elevated: Bool
    public var surfaceOpacity: Double
    @Environment(\.isInsideCard) private var isInsideCard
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

    @ViewBuilder public var body: some View {
        if elevated || !isInsideCard { panel }
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(iOS)
        // Same hairline + layered soft lift as `softLift(in:)`, so cards, tiles and controls share one edge.
        return ZStack {
            SoftLiftShadow(shape: shape, elevated: elevated)
            shape.fill(NoopVisualStyle.surface)
        }
        .overlay(shape.strokeBorder(NoopVisualStyle.liftHairline, lineWidth: NoopVisualStyle.liftHairlineWidth))
        .opacity(surfaceOpacity)
        #else
        return shape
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
        environment(\.isInsideCard, true).background {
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
        modifier(DashboardGlass(shape: shape, frosted: false))
    }

    /// Glass washed with the card surface colour. Its system rim reads as soft as a card hairline,
    /// so glass tiles can sit among cards without a darker outline.
    func frostedGlass<S: Shape>(in shape: S) -> some View {
        modifier(DashboardGlass(shape: shape, frosted: true))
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
    let frosted: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS) || os(macOS)
        if opaque {
            content.background(NoopVisualStyle.surface, in: shape)
        } else if #available(iOS 26, macOS 26, *) {
            content.glassEffect(frosted ? .regular.tint(NoopVisualStyle.surface.opacity(0.6)).interactive()
                                        : .regular.interactive(), in: shape)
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

/// Neutral hairline + small layered drop shadow for compact controls and tiles (pills, search
/// fields, shortcut tiles). Mirrors a "1px ring + 2px soft drop" elevation: a quiet edge in both
/// appearances, never tinted. The shadow is cut out under the shape, so it also works beneath
/// translucent Liquid Glass without darkening the glass or shadowing the label inside it.
public extension View {
    func softLift<S: InsettableShape>(in shape: S) -> some View {
        modifier(SoftLift(shape: shape))
    }
}

private struct SoftLift<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                SoftLiftShadow(shape: shape, elevated: false)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay {
                shape.strokeBorder(NoopVisualStyle.liftHairline, lineWidth: NoopVisualStyle.liftHairlineWidth)
                    .allowsHitTesting(false)
            }
    }
}

/// The layered neutral drop under a lifted surface: a tight 2pt contact shadow plus a soft 4pt
/// ambient one (and a wider third layer for `elevated` popovers). Never tinted, and only the part
/// outside the shape is drawn.
struct SoftLiftShadow<S: InsettableShape>: View {
    let shape: S
    let elevated: Bool

    var body: some View {
        // The caster is inset 1pt so its anti-aliased edge stays hidden under the surface; drawn at
        // full size it left a dark fringe that read as a heavy outline.
        let caster = shape.inset(by: 1)
        ZStack {
            caster.fill(Color.black)
                .shadow(color: NoopVisualStyle.shadow.opacity(0.08), radius: 1.5, y: 2)
            caster.fill(Color.black)
                .shadow(color: NoopVisualStyle.shadow.opacity(0.05), radius: 6, y: 4)
            if elevated {
                caster.fill(Color.black)
                    .shadow(color: NoopVisualStyle.shadow.opacity(0.06), radius: 14, y: 10)
            }
        }
        // Cut the caster out under the surface, so translucent glass or a reduced card opacity
        // never shows the black fill through.
        .mask {
            Rectangle().padding(-40)
                .overlay { shape.fill(Color.black).blendMode(.destinationOut) }
                .compositingGroup()
        }
        .accessibilityHidden(true)
    }
}
