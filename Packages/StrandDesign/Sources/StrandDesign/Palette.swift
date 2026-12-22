import SwiftUI

extension Color {
    /// OKLCH → OKLab → linear sRGB. Bound out-of-gamut channels before compositing.
    static func oklch(_ lightness: Double, _ chroma: Double, _ hue: Double) -> Color {
        let angle = hue * .pi / 180
        let a = chroma * cos(angle), b = chroma * sin(angle)
        func cube(_ x: Double) -> Double { x * x * x }
        let l = cube(lightness + 0.3963377774 * a + 0.2158037573 * b)
        let m = cube(lightness - 0.1055613458 * a - 0.0638541728 * b)
        let s = cube(lightness - 0.0894841775 * a - 1.2914855480 * b)
        func channel(_ x: Double) -> Double { min(1, max(0, x)) }
        return Color(.sRGBLinear,
                     red: channel(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                     green: channel(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                     blue: channel(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}

/// A colour in OKLCH: perceived lightness, chroma and hue in degrees.
struct OKLCH: Equatable {
    var l, c, h: Double

    init(_ l: Double, _ c: Double, _ h: Double) { (self.l, self.c, self.h) = (l, c, h) }

    /// From gamma-encoded sRGB in 0...1.
    init(red: Double, green: Double, blue: Double) {
        func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = linear(red), g = linear(green), b = linear(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        self.init(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, hypot(a, bb), atan2(bb, a) * 180 / .pi)
    }

    /// Linear sRGB, possibly out of gamut.
    var linearRGB: [Double] {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        func cube(_ x: Double) -> Double { x * x * x }
        let l = cube(self.l + 0.3963377774 * a + 0.2158037573 * b)
        let m = cube(self.l - 0.1055613458 * a - 0.0638541728 * b)
        let s = cube(self.l - 0.0894841775 * a - 1.2914855480 * b)
        return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
    }

    /// The luminous start of a ramp that ends in this colour: lighter at the same hue, with as much of its
    /// chroma as sRGB can show there. Fading the tint instead mixes it with the card and turns it grey.
    var rampStart: OKLCH {
        var start = OKLCH(max(l, min(0.93, l + 0.2)), c, h)
        while start.c > 0.005, !start.linearRGB.allSatisfy({ (-0.001...1.001).contains($0) }) { start.c -= 0.005 }
        return start
    }

    /// Gamma-encoded sRGB, clamped to the gamut.
    var sRGB: (r: Double, g: Double, b: Double) {
        let v = linearRGB.map { x -> Double in
            let x = min(1, max(0, x))
            return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        }
        return (v[0], v[1], v[2])
    }
}

extension Color {
    /// See `OKLCH.rampStart`. Follows the appearance of a dynamic colour.
    var rampStart: Color {
        #if os(watchOS)
        let c = rgbaComponents
        let s = OKLCH(red: c.r, green: c.g, blue: c.b).rampStart.sRGB
        return Color(.sRGB, red: s.r, green: s.g, blue: s.b, opacity: c.a)
        #elseif canImport(UIKit)
        let base = UIColor(self)
        return Color(uiColor: UIColor { trait in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            base.resolvedColor(with: trait).getRed(&r, green: &g, blue: &b, alpha: &a)
            let s = OKLCH(red: r, green: g, blue: b).rampStart.sRGB
            return UIColor(red: s.r, green: s.g, blue: s.b, alpha: a)
        })
        #elseif canImport(AppKit)
        let base = NSColor(self)
        return Color(nsColor: NSColor(name: nil) { appearance in
            var resolved = base
            appearance.performAsCurrentDrawingAppearance { resolved = base.usingColorSpace(.sRGB) ?? base }
            guard resolved.colorSpace.colorSpaceModel == .rgb else { return resolved }
            let s = OKLCH(red: resolved.redComponent, green: resolved.greenComponent,
                          blue: resolved.blueComponent).rampStart.sRGB
            return NSColor(srgbRed: s.r, green: s.g, blue: s.b, alpha: resolved.alphaComponent)
        })
        #else
        return self
        #endif
    }
}

// MARK: - Hex Color Helper

public extension Color {
    /// Parse a hex string ("#0B0D12" / "0B0D12" RGB, or "#AARRGGBB"/"RRGGBBAA" RGBA) to sRGB
    /// components in 0...1. Shared by `Color(hex:)` and the dynamic `Color(light:dark:)` provider.
    static func sRGBComponents(hex: String) -> (r: Double, g: Double, b: Double, a: Double) {
        let raw = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&int)
        switch raw.count {
        case 8: // RRGGBBAA
            return (Double((int >> 24) & 0xFF) / 255.0, Double((int >> 16) & 0xFF) / 255.0,
                    Double((int >> 8) & 0xFF) / 255.0, Double(int & 0xFF) / 255.0)
        default: // RRGGBB (6) and any fallback
            return (Double((int >> 16) & 0xFF) / 255.0, Double((int >> 8) & 0xFF) / 255.0,
                    Double(int & 0xFF) / 255.0, 1.0)
        }
    }

    /// Create a Color from a hex string like "#0B0D12" or "0B0D12" (RGB) or "#AARRGGBB" / "RRGGBBAA".
    /// Supported lengths: 6 (RGB), 8 (RGBA).
    init(hex: String) {
        let c = Color.sRGBComponents(hex: hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    /// A colour that resolves to `light` or `dark` (both hex strings) per the active appearance.
    /// Backed by a `UIColor`/`NSColor` dynamic provider, so a single token automatically re-resolves
    /// at every one of its call sites when the colour scheme flips — no per-view environment plumbing.
    /// This is the whole light-theme strategy: only the token definitions change, never the call sites.
    init(light: String, dark: String) {
        // #2393: parse BOTH hexes ONCE, here, and let the provider pick between two ready tuples.
        //
        // The provider closure is not called once per token — it is called once per RESOLUTION, and the
        // liquid layer resolves on every frame: `Color.liquidComponents()` asks for
        // `NSColor(self).usingColorSpace(.sRGB)` (`LiquidCore.swift`), which re-invokes this closure,
        // which used to run `trimmingCharacters` + `Scanner.scanHexInt64` over a string. A reporter
        // profiling NOOP at a third to half a CPU core on macOS found `Color.sRGBComponents(hex:)` and
        // `closure #1 in Color.init(light:dark:)` among the hot leaves (#2393).
        //
        // A cache would also have removed the cost, and a cache is the wrong shape for it: it needs a
        // key, a lock (a dynamic provider can resolve off the main thread) and an eviction story, to
        // re-derive per frame a value that cannot change after this line. The tokens are `static let`
        // (`NoopVisualStyle`, `StrandPalette`), so this runs once per token for the life of the process.
        // One declaration rather than two `let`s: watchOS resolves straight to the dark hex, so a separate
        // `lightComponents` would be unused on that platform and warn. A pair that is always read as a
        // whole has no such half.
        let components = (light: Color.sRGBComponents(hex: light), dark: Color.sRGBComponents(hex: dark))
        #if os(watchOS)
        // watchOS has no UITraitCollection / dynamic-provider UIColor, and our watch app is effectively
        // always dark, so a token resolves straight to its dark hex. No per-scheme plumbing on the wrist.
        self.init(.sRGB, red: components.dark.r, green: components.dark.g,
                  blue: components.dark.b, opacity: components.dark.a)
        #elseif canImport(UIKit)
        self.init(UIColor { trait in
            let c = trait.userInterfaceStyle == .dark ? components.dark : components.light
            return UIColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let c = isDark ? components.dark : components.light
            return NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
        })
        #else
        self.init(.sRGB, red: components.dark.r, green: components.dark.g,
                  blue: components.dark.b, opacity: components.dark.a)
        #endif
    }
}

// MARK: - Strand Palette
//
// Score and metric identities come from ScoreRamp. User accents apply to controls.

public enum StrandPalette {

    // MARK: Surfaces — deep navy canvas, tinted frosted cards
    // Background is a near-black navy (NOT pure black); cards float just above it.
    public static let surfaceBase    = NoopVisualStyle.canvas
    public static let surfaceRaised  = NoopVisualStyle.surface
    public static let surfaceOverlay = NoopVisualStyle.surfaceTop
    public static let surfaceInset   = NoopVisualStyle.inset
    public static let hairline       = NoopVisualStyle.border
    public static let hairlineStrong = NoopVisualStyle.borderHighlight

    // MARK: Text — deep navy-ink on paper / cool off-white on navy
    public static let textPrimary    = NoopVisualStyle.primaryText
    public static let textSecondary  = NoopVisualStyle.secondaryText
    public static let textTertiary   = NoopVisualStyle.tertiaryText

    // MARK: Text ON a permanently-dark surface (scheme-invariant)
    // Use these — NOT textPrimary/Secondary/Tertiary — for labels/pills drawn over a fill that is pinned
    // dark in BOTH themes (e.g. the over-sky ScreenScaffold title, on the time-of-day sky backdrop). The
    // regular text tokens FLIP to dark ink in Light mode, so on a fixed-dark surface they render
    // dark-on-near-black and vanish (#1013). These hold the light-on-dark values in BOTH schemes, so a
    // label always reads. (The Liquid hero card USED to need these, but its `heroFill` is theme-aware as of
    // #1160, so the hero now uses the normal text* tokens.)
    public static let onDarkPrimary   = Color(hex: "#F4F6F8")
    public static let onDarkSecondary = Color(hex: "#C8CFD8")
    public static let onDarkTertiary  = Color(hex: "#8A94A4")

    // MARK: Liquid hero card surface (#1160/#1161)
    // Was pinned near-black in BOTH themes, which read as a broken dark block in Light mode (#1160) and
    // never honoured card transparency (#1161). Now THEME-AWARE: near-black in Dark, frosted white in
    // Light, so the hero fits in with the other cards. Its own text uses the regular text*/tint tokens
    // (which flip) — NOT onDark*, which stays fixed for the genuinely-always-dark SKY backdrop
    // (ScreenScaffold's over-sky title). 8-digit hex = RRGGBBAA (alpha last).
    public static let heroFill   = Color(light: "FFFFFFD9", dark: "0D0E14CC")
    public static let heroBorder = Color(light: "0000001A", dark: "FFFFFF1C")

    // MARK: Glow — ambient bloom behind heroes / charts (additive on dark; faint warm on light)
    public static let glowAmbient    = NoopVisualStyle.mintGlow.opacity(0.28)

    // MARK: Accent — chrome anchor (links, selection, focus, generic accent). USER-SELECTABLE (mint /
    // WHOOP blue / custom) via `accentChoice` below, default mint (#1068). Only the chrome accent is
    // user-themed — the recovery/strain/sleep DATA worlds use fixed colours.
    /// The user's chrome-accent choice. Set from `@AppStorage(AccentColor.storageKey)` at the app root
    /// via `.noopAccent(...)`; the four accessors below branch on it. Default mint.
    public static var accentChoice: AccentColor = .mint
    /// The custom accent's hex, used only when `accentChoice == .custom`. Set alongside `accentChoice`.
    public static var customAccentHex: String = AccentColor.defaultCustomHex
    public static var accent: Color { accentChoice.accent }
    public static var accentHover: Color { accentChoice.accentHover }
    public static var accentMuted: Color { accentChoice.accentMuted }
    /// Focus ring color — the same accent, on both schemes.
    public static var focusRing: Color { accentChoice.focusRing }
    /// Opacity for dimmed/disabled sections (shared so screens don't invent their own value).
    public static let disabledOpacity: Double = 0.45
    /// Liquid-scene activity tint shared by heart-rate feedback and transient sync chrome.
    public static let liquidHeart = Color(light: "#EB0359", dark: "#FF5C80")

    // MARK: Sleep stages — peach awake, sky REM, blue core and violet deep sleep.
    public static let sleepAwake = Color(light: "#E86B2D", dark: "#FFAD79")
    public static let sleepLight = Color(light: "#355CFB", dark: "#5F9BFF")
    public static let sleepDeep = Color(light: "#8010E8", dark: "#A28BFF")
    public static let sleepREM = Color(light: "#1597ED", dark: "#ACD9FF")

    /// The sky over 24 hours, from midnight to midnight.
    // OKLCH: night .52 .17 283 • dawn .86 .10 62 • noon .87 .08 225 • dusk .77 .14 42
    public static let daySky: [Gradient.Stop] = {
        let night = Color(hex: "#5F55C6"), noon = Color(hex: "#9AE0FC")
        return [.init(color: night, location: 0), .init(color: night, location: 0.18),
                .init(color: Color(hex: "#FFC28C"), location: 0.29),
                .init(color: noon, location: 0.42), .init(color: noon, location: 0.62),
                .init(color: Color(hex: "#FE946A"), location: 0.78),
                .init(color: night, location: 0.92), .init(color: night, location: 1)]
    }()

    // MARK: HR zones — Bevel Z1–Z5. Keep zone identity independent of status colours.
    public static let zone1 = Color(hex: "#2885F5")
    public static let zone2 = Color(hex: "#FFCC00")
    public static let zone3 = Color(hex: "#FF9F0A")
    public static let zone4 = Color(hex: "#FF3B40")
    public static let zone5 = Color(hex: "#8B40F6")

    /// HR zones indexed 1...5; index 0 mirrors zone1 for convenience.
    public static let hrZones = [zone1, zone1, zone2, zone3, zone4, zone5]

    // MARK: Status
    public static let statusPositive = NoopVisualStyle.mint
    public static let statusWarning = Color(light: "#E05A00", dark: "#FFAB2E")
    public static let statusCritical = Color(light: "#E5262F", dark: "#FF5C5C")

    // MARK: Per-metric accents — HRV / SpO₂ / energy / risk.
    public static let metricCyan = Color(light: "#0390C0", dark: "#34BEF2")
    public static let metricPurple = Color(light: "#7C43FA", dark: "#A798FF")
    public static let metricAmber = Color(light: "#EB641D", dark: "#FF983F")
    public static let metricRose = Color(light: "#EB0359", dark: "#FF5C80")

    // MARK: Domain accents and gradients

    // Charts and rings share the exact ramp. Adaptive accents keep small labels legible.
    public static let chargeColor = NoopVisualStyle.mint
    // Exercise figure
    public static let figureNear = Color(light: "#C3C8D1", dark: "#A9B1BF")
    public static let figureFar = Color(light: "#9DA4B0", dark: "#7C8595")
    public static let figureMuscle = Color(light: "#F2682C", dark: "#FF7A3D")
    public static let figureProp = Color(light: "#D8B48A", dark: "#8A7258")
    public static let figureWeight = Color(light: "#2B3140", dark: "#2A303D")

    public static let effortColor = NoopVisualStyle.iconOrange
    public static let restColor = NoopVisualStyle.iconViolet
    public static let chargeDeep = ScoreRamp.recovery.tip
    public static let effortDeep = ScoreRamp.effort.tip
    public static let restDeep = ScoreRamp.rest.tip
    public static let chargeBright = ScoreRamp.recovery.colors[1]
    public static let effortBright = ScoreRamp.effort.colors[1]
    public static let restBright = ScoreRamp.rest.colors[1]
    public static let chargeGlow = chargeColor
    public static let effortGlow = effortColor
    public static let restGlow = restColor
    public static let restLine = restBright
    public static var chargeGradient: Gradient { ScoreRamp.recovery.gradient }
    public static var effortGradient: Gradient { ScoreRamp.effort.gradient }
    public static var restGradient: Gradient { ScoreRamp.rest.gradient }

    public static let breathingColor = NoopVisualStyle.mint
    public static let breathingBright = NoopVisualStyle.mintGlow
    public static let breathingDeep = NoopVisualStyle.mintDeep
    public static let recoveryIntervals = [ScoreRamp.effort.tip, NoopVisualStyle.iconBlue, ScoreRamp.rest.tip]

    /// Calm blue, balanced green, high orange: the bands Today's stress scale shows.
    public static let stressDeep = NoopVisualStyle.iconBlue
    public static let stressColor = NoopVisualStyle.iconGreen
    public static let stressBright = NoopVisualStyle.iconOrange
    public static let stressGlow = stressBright
    /// Passes through teal and yellow. A straight blend of the three bands turns grey and olive on the way.
    public static let stressStops: [Gradient.Stop] = [
        .init(color: stressDeep, location: 0), .init(color: NoopVisualStyle.movement, location: 0.27),
        .init(color: stressColor, location: 0.5), .init(color: signalYellow, location: 0.74),
        .init(color: stressBright, location: 1)
    ]
    public static let stressGradient = Gradient(stops: stressStops)

    public static let scenicCenter = NoopVisualStyle.surfaceTop
    public static let scenicEdge = NoopVisualStyle.canvas
    public static let scenicStar = NoopVisualStyle.secondaryText
    public static let cardFillTop = NoopVisualStyle.surfaceTop
    public static let cardFillBottom = NoopVisualStyle.surfaceBottom
    public static let onAccent = Color.white
    public static var accentGradient: Gradient { Gradient(colors: [accentHover, accent]) }

    /// The bright core dot at a gauge arc tip / sparkline head. White reads as a highlight on the dark
    /// canvas; on light it would vanish into the white card, so it flips to a deep ink that reads as a
    /// crisp centre on the (deepened) coloured tip bead.
    public static let tipCore       = NoopVisualStyle.primaryText
    /// High-vis signal yellow — sparing emphasis (badges / alerts); deepened on light to stay visible.
    public static let signalYellow  = Color(light: "#E8A800", dark: "#FFD63D")
    // MARK: Score labels

    /// The state word for a recovery score, per spec §9.3.
    /// DEPLETED · LOW · MODERATE · PRIMED · PEAK
    public static func recoveryState(_ score: Double) -> String {
        switch score {
        case ..<25:  return String(localized: "DEPLETED", bundle: .module)
        case ..<50:  return String(localized: "LOW", bundle: .module)
        case ..<70:  return String(localized: "MODERATE", bundle: .module)
        case ..<88:  return String(localized: "PRIMED", bundle: .module)
        default:     return String(localized: "PEAK", bundle: .module)
        }
    }

    /// A correlation's colour: green together, red apart, neutral when there is no link to speak of.
    /// Always solid. A faded red or green reads as a washed-out pink or grey.
    public static func correlationColor(_ r: Double) -> Color {
        abs(r) < 0.1 ? textSecondary : r > 0 ? statusPositive : statusCritical
    }

    /// HR-zone color for a 0...5 zone index (clamped).
    public static func hrZoneColor(_ zone: Int) -> Color {
        let z = max(1, min(5, zone))
        return hrZones[z]
    }

    /// Color for a sleep stage by canonical name (awake/light/deep/rem).
    public static func sleepStageColor(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: return sleepAwake
        case .light: return sleepLight
        case .deep:  return sleepDeep
        case .rem:   return sleepREM
        }
    }

    // Brand sleep ramps for the two stepped-hypnogram styles, so the chart reads like the app it's modelled
    // on. Ribbon = Oura's ramp (cream awake + blues, sampled from the ring's app); Filled = Garmin's
    // (blue light/deep + magenta REM). Opt-in only (Sleep-tab stepped chart) — every other Hypnogram caller
    // keeps `sleepStageColor`. (#sleep-chart-style)
    //
    // WHY THERE IS A LIGHT VARIANT. Both source apps are dark-tuned, so the ramps shipped flat — the same
    // hex in both schemes. On the light card those bands are drawn on near-white (`NoopVisualStyle.surface`
    // = #FFFFFF; a real Sleep-screen capture samples #FEFEFF), and measured there the Oura ramp collapses:
    // three of its four bands fall under the 3:1 non-text minimum and `awake` #EAE3D3 sits at **1.28:1**,
    // i.e. not drawn. That is not a rare band — on one real ring night awake was 64% of the chart.
    //
    // HOW THE LIGHT VALUES WERE DERIVED (not eyeballed, and not invented hues). Clamping each band on its
    // own to 3:1 is the obvious fix and it BREAKS THE RAMP: Oura `rem` → #1E9EDD and `light` → #239FD5 land
    // 1.00:1 apart, two adjacent stages the same colour. Instead ONE uniform HLS-lightness scale is applied
    // per ramp, pinned so the ramp's lightest band reaches 3:1 on white — Oura ×0.575, Garmin ×0.912. Hue
    // and saturation are untouched, so it is still recognisably the brand ramp; stage ORDERING survives;
    // and the intra-ramp separation is no worse than the shipped dark ramp's (pinned in
    // `BrandSleepRampTests`).
    static let oSleepAwake = Color(light: BrandSleepRamp.ouraAwake.light, dark: BrandSleepRamp.ouraAwake.dark)
    static let oSleepREM   = Color(light: BrandSleepRamp.ouraREM.light,   dark: BrandSleepRamp.ouraREM.dark)
    static let oSleepLight = Color(light: BrandSleepRamp.ouraLight.light, dark: BrandSleepRamp.ouraLight.dark)
    static let oSleepDeep  = Color(light: BrandSleepRamp.ouraDeep.light,  dark: BrandSleepRamp.ouraDeep.dark)
    static let gSleepAwake = Color(light: BrandSleepRamp.garminAwake.light, dark: BrandSleepRamp.garminAwake.dark)
    static let gSleepREM   = Color(light: BrandSleepRamp.garminREM.light,   dark: BrandSleepRamp.garminREM.dark)
    static let gSleepLight = Color(light: BrandSleepRamp.garminLight.light, dark: BrandSleepRamp.garminLight.dark)
    static let gSleepDeep  = Color(light: BrandSleepRamp.garminDeep.light,  dark: BrandSleepRamp.garminDeep.dark)

    /// The brand ramps as hex PAIRS, so the properties above can be asserted in a test — a `SwiftUI.Color`
    /// built from a dynamic provider cannot be read back. `.dark` is the shipped ramp, unchanged.
    enum BrandSleepRamp {
        static let ouraAwake   = (light: "#AD9153", dark: "#EAE3D3")
        static let ouraREM     = (light: "#1A8AC2", dark: "#90D0F0")
        static let ouraLight   = (light: "#176B8E", dark: "#40B0E0")
        static let ouraDeep    = (light: "#12374A", dark: "#206080")
        static let garminAwake = (light: "#EF52E3", dark: "#F26FE8")
        static let garminREM   = (light: "#D91EC7", dark: "#E22DD0")
        static let garminLight = (light: "#3099F0", dark: "#4AA6F2")
        static let garminDeep  = (light: "#2168C5", dark: "#2472D8")

        /// Oura's ramp in STAGE order (awake → rem → light → deep), which is not the same as luminance
        /// order — Garmin's `light` is lighter than its `rem`. What the light pass must preserve is each
        /// ramp's OWN luminance order, whatever it is; that is what the tests assert.
        static let oura   = [ouraAwake, ouraREM, ouraLight, ouraDeep]
        /// Garmin's ramp in stage order.
        static let garmin = [garminAwake, garminREM, garminLight, garminDeep]
    }

    /// A sleep-stage colour in a chosen ramp: NOOP's own tokens, Oura's (Ribbon), or Garmin's (Garmin Fill).
    public static func sleepStageColor(_ stage: SleepStage, palette: SleepStagePalette) -> Color {
        switch palette {
        case .noop: return sleepStageColor(stage)
        case .oura:
            switch stage {
            case .awake: return oSleepAwake
            case .light: return oSleepLight
            case .deep:  return oSleepDeep
            case .rem:   return oSleepREM
            }
        case .garmin:
            switch stage {
            case .awake: return gSleepAwake
            case .light: return gSleepLight
            case .deep:  return gSleepDeep
            case .rem:   return gSleepREM
            }
        }
    }

    // MARK: - Linear gradient stop interpolation

    /// Interpolate a set of gradient stops at a normalized position 0...1.
    /// Clamps out-of-range positions to the end stops.
    public static func sample(stops: [Gradient.Stop], at position: Double) -> Color {
        guard let first = stops.first else { return .clear }
        guard stops.count > 1 else { return first.color }
        let t = min(max(position, 0.0), 1.0)

        // Find the bracketing pair.
        var lower = stops[0]
        var upper = stops[stops.count - 1]
        for i in 0..<(stops.count - 1) {
            let a = stops[i]
            let b = stops[i + 1]
            if t >= a.location && t <= b.location {
                lower = a
                upper = b
                break
            }
        }
        let span = upper.location - lower.location
        let localT = span > 0 ? (t - lower.location) / span : 0
        return interpolate(lower.color, upper.color, localT)
    }

    /// Linear-interpolate two colors in sRGB space.
    static func interpolate(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let ca = ColorComponentCache.components(of: a)
        let cb = ColorComponentCache.components(of: b)
        let tt = min(max(t, 0.0), 1.0)
        return Color(
            .sRGB,
            red:   ca.r + (cb.r - ca.r) * tt,
            green: ca.g + (cb.g - ca.g) * tt,
            blue:  ca.b + (cb.b - ca.b) * tt,
            opacity: ca.a + (cb.a - ca.a) * tt
        )
    }
}

// MARK: - Resolved-component memo cache
//
// PERF: `interpolate(_:_:_:)` is the leaf of ALL gradient sampling — every sparkline point, every pip
// segment, every gauge tip, every heat-strip cell calls `sample(stops:at:)` → `interpolate`, which used
// to build a fresh UIColor/NSColor and run `getRed()` on BOTH endpoints on every single call. The stop
// colours are a tiny fixed set of static `let`s, so resolving them over and over dominated the draw.
//
// This memoizes the resolved sRGB components per Color. Crucially the cache is keyed on the CURRENT
// resolved appearance as well as the Color, because the palette tokens are dynamic `Color(light:dark:)`
// providers that resolve to DIFFERENT components per light/dark — so a bare Color key would return a
// stale, wrong-scheme value after an appearance flip. Including the appearance token in the key makes
// the cache miss (and re-resolve) exactly when the scheme changes, so the output stays byte-identical to
// calling `rgbaComponents` directly. Bounded so a pathological caller can't grow it without limit.
enum ColorComponentCache {
    private static var store: [Key: (r: Double, g: Double, b: Double, a: Double)] = [:]
    private static let lock = NSLock()

    private struct Key: Hashable {
        let color: Color
        let appearance: Int
    }

    /// A small integer identifying the current resolved appearance (light vs dark), matching the trait
    /// that `UIColor(color)` / `NSColor(color)` resolves against at this call site.
    private static var appearanceToken: Int {
        #if os(watchOS)
        // No UITraitCollection on watchOS; the watch app is always dark, so the cache key is constant.
        return 1
        #elseif canImport(UIKit)
        return UITraitCollection.current.userInterfaceStyle == .dark ? 1 : 0
        #elseif canImport(AppKit)
        let match = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua ? 1 : 0
        #else
        return 0
        #endif
    }

    static func components(of color: Color) -> (r: Double, g: Double, b: Double, a: Double) {
        let key = Key(color: color, appearance: appearanceToken)
        lock.lock()
        if let hit = store[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let resolved = color.rgbaComponents
        lock.lock()
        // Cap the cache so an adversarial stream of unique colours can't grow it unboundedly; the real
        // working set is the handful of static palette stops, so this ceiling is never hit in practice.
        if store.count > 512 { store.removeAll(keepingCapacity: true) }
        store[key] = resolved
        lock.unlock()
        return resolved
    }
}

// MARK: - Sleep stage enum (shared with Hypnogram)

public enum SleepStage: String, CaseIterable, Sendable {
    case awake
    case light
    case deep
    case rem

    /// Display label.
    public var label: String {
        switch self {
        case .awake: return String(localized: "Awake", bundle: .module)
        case .light: return String(localized: "Light", bundle: .module)
        case .deep:  return String(localized: "Deep", bundle: .module)
        case .rem:   return "REM"
        }
    }

    /// Vertical band order (top = awake, bottom = deep) for hypnogram layout.
    public var bandRank: Int {
        switch self {
        case .awake: return 0
        case .rem:   return 1
        case .light: return 2
        case .deep:  return 3
        }
    }
}

// MARK: - Color component extraction

extension Color {
    /// Resolve to sRGB RGBA components in 0...1. Works on macOS 13+ via platform color bridge.
    var rgbaComponents: (r: Double, g: Double, b: Double, a: Double) {
        #if canImport(AppKit)
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #elseif canImport(UIKit)
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #else
        return (0, 0, 0, 1)
        #endif
    }
}

#if DEBUG
#Preview("Palette") {
    ScrollView {
        VStack(alignment: .leading, spacing: 24) {
            swatchRow("Surfaces", [
                ("base", StrandPalette.surfaceBase),
                ("raised", StrandPalette.surfaceRaised),
                ("overlay", StrandPalette.surfaceOverlay),
                ("inset", StrandPalette.surfaceInset),
                ("hairline", StrandPalette.hairline),
                ("hairline.strong", StrandPalette.hairlineStrong),
            ])
            swatchRow("Text", [
                ("primary", StrandPalette.textPrimary),
                ("secondary", StrandPalette.textSecondary),
                ("tertiary", StrandPalette.textTertiary),
            ])
            swatchRow("Accent", [
                ("accent", StrandPalette.accent),
                ("hover", StrandPalette.accentHover),
                ("muted", StrandPalette.accentMuted),
            ])
            VStack(alignment: .leading, spacing: 8) {
                Text("RECOVERY GRADIENT").font(.caption).foregroundStyle(StrandPalette.textTertiary)
                LinearGradient(gradient: ScoreRamp.recovery.gradient, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 36).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("STRAIN RAMP").font(.caption).foregroundStyle(StrandPalette.textTertiary)
                LinearGradient(gradient: ScoreRamp.effort.gradient, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 36).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            swatchRow("Sleep stages", [
                ("awake", StrandPalette.sleepAwake),
                ("light", StrandPalette.sleepLight),
                ("deep", StrandPalette.sleepDeep),
                ("REM", StrandPalette.sleepREM),
            ])
            swatchRow("HR zones", [
                ("Z1", StrandPalette.zone1), ("Z2", StrandPalette.zone2),
                ("Z3", StrandPalette.zone3), ("Z4", StrandPalette.zone4),
                ("Z5", StrandPalette.zone5),
            ])
        }
        .padding(24)
    }
    .frame(width: 520, height: 760)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}

@ViewBuilder
private func swatchRow(_ title: String, _ items: [(String, Color)]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title.uppercased())
            .font(.caption)
            .foregroundStyle(StrandPalette.textTertiary)
        HStack(spacing: 10) {
            ForEach(items, id: \.0) { name, color in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color)
                        .frame(width: 64, height: 48)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(StrandPalette.hairline, lineWidth: 1))
                    Text(name).font(.system(size: 9)).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }
}
#endif

// MARK: - Fixed-hue tokens (board UI fix 7)
// Values moved verbatim out of Strand/Screens so screens hold no literal colours. Zero visual change.
public extension StrandPalette {
    /// Pure white for marks drawn on the always-dark sleep sky / photo scrims. Use with `.opacity`.
    static let onDark = Color.white
    /// Pure black for scrims and shadows over the sleep sky. Use with `.opacity`.
    static let scrimDark = Color.black
    /// Recording light: not recording (was TodayView literal).
    static let recordingOff = Color(red: 0.98, green: 0.27, blue: 0.23)
    /// Workout route stroke, Effort amber (MapKit needs a platform colour: wrap with UIColor/NSColor).
    static let routeEffort = ScoreRamp.effort.tip
    /// Sleep night-sky gradient stops, top → bottom.
    static let nightSkyTop = Color(red: 0.04, green: 0.06, blue: 0.14)
    static let nightSkyMid = Color(red: 0.06, green: 0.09, blue: 0.18)
    static let nightSkyLow = Color(red: 0.03, green: 0.05, blue: 0.10)
    /// Sleep veil gradient stops (the panel over the sky).
    static let nightVeilTop = Color(red: 0.05, green: 0.08, blue: 0.16)
    static let nightVeilMid = Color(red: 0.08, green: 0.12, blue: 0.22)
}
