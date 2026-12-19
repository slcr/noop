import SwiftUI

/// Colours for an age readout (Body Age, Fitness Age) against your real age, as OKLCH ramps converted to
/// sRGB like `ScoreRamp`: a luminous start, a midtone and a saturated tip at one hue, so gradients stay
/// clean instead of passing through grey. Older is the Effort ramp (h 94 → 45); younger is a mint ramp
/// (h 172 → 166). `text` is a darker step of the same hue for small type on a light surface.
public enum AgeTone: Sendable {
    case younger, older, neutral

    public init(delta: Double, threshold: Double = 0.05) {
        self = abs(delta) < threshold ? .neutral : (delta > 0 ? .older : .younger)
    }

    /// Start → middle → tip.
    public var ramp: [Color] {
        switch self {
        // .927 .110 94 → .824 .164 78 → .712 .191 45 (ScoreRamp.effort)
        case .older:   return [Color(hex: "#FFE68F"), Color(hex: "#FFB624"), Color(hex: "#FF7221")]
        // .930 .090 172 → .840 .150 168 → .700 .135 166
        case .younger: return [Color(hex: "#A8FCE1"), Color(hex: "#49E9B8"), Color(hex: "#2AB88B")]
        case .neutral: return [StrandPalette.textTertiary.opacity(0.5), StrandPalette.textTertiary]
        }
    }

    /// The saturated end of the ramp: markers, bars, dots.
    public var tip: Color { ramp[ramp.count - 1] }

    /// Small text in this tone: the ramp tip on dark, a deeper step of the same hue on light
    /// (older .620 .155 48, younger .560 .105 166) so it stays legible on white.
    public var text: Color {
        switch self {
        case .older:   return Color(light: "#CE631F", dark: "#FFB624")
        case .younger: return Color(light: "#228866", dark: "#49E9B8")
        case .neutral: return StrandPalette.textSecondary
        }
    }

    /// A horizontal ramp from the midtone to the tip, for bars and arc segments.
    public var gradient: LinearGradient {
        LinearGradient(colors: Array(ramp.suffix(2)), startPoint: .leading, endPoint: .trailing)
    }
}
