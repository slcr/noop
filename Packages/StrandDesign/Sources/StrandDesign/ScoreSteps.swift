import SwiftUI

/// Four OKLCH steps from low to high, for tiles that encode a score by colour, such as the calendar.
///
/// Effort and Rest move through even lightness steps: away from the card's white in light
/// mode and away from its navy in dark mode, so a high score always stands out most. Dark Effort starts at ember
/// red, because a dark orange is brown. Charge changes hue instead, like its ring. Every step is inside sRGB and each carries the ink that reads best on it.
public struct ScoreSteps {
    struct Step {
        let light, dark: OKLCH

        init(_ light: (Double, Double, Double), _ dark: (Double, Double, Double)) {
            self.light = OKLCH(light.0, light.1, light.2)
            self.dark = OKLCH(dark.0, dark.1, dark.2)
        }
    }

    let steps: [Step]
    private let fills: [Color]
    private let inks: [Color]

    init(_ steps: [Step]) {
        self.steps = steps
        fills = steps.map { Color(light: $0.light.hex, dark: $0.dark.hex) }
        inks = steps.map { Color(light: $0.light.ink.hex, dark: $0.dark.ink.hex) }
    }

    /// `level` runs from 0 (low) to 3 (high).
    public func fill(_ level: Int) -> Color { fills[level] }
    /// Text and marks on `fill(level)`.
    public func ink(_ level: Int) -> Color { inks[level] }

    /// Coral, amber, lime, green.
    public static let charge = ScoreSteps([
        Step((0.70, 0.190, 18), (0.67, 0.190, 18)),
        Step((0.83, 0.150, 76), (0.79, 0.155, 74)),
        Step((0.88, 0.200, 121), (0.84, 0.190, 122)),
        Step((0.74, 0.210, 146), (0.71, 0.200, 147)),
    ])
    public static let effort = ScoreSteps([
        Step((0.95, 0.050, 88), (0.40, 0.105, 28)),
        Step((0.87, 0.115, 78), (0.52, 0.155, 33)),
        Step((0.79, 0.150, 62), (0.65, 0.190, 40)),
        Step((0.71, 0.190, 45), (0.78, 0.155, 62)),
    ])
    public static let rest = ScoreSteps([
        Step((0.93, 0.033, 284), (0.36, 0.090, 285)),
        Step((0.80, 0.103, 284), (0.47, 0.150, 285)),
        Step((0.67, 0.175, 285), (0.575, 0.195, 286)),
        Step((0.54, 0.235, 286), (0.69, 0.155, 287)),
    ])
}

extension OKLCH {
    static let darkInk = OKLCH(0.20, 0.015, 268)
    static let lightInk = OKLCH(0.99, 0, 0)

    var hex: String {
        let c = sRGB
        return String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()),
                      Int((c.b * 255).rounded()))
    }

    /// WCAG contrast ratio, 1...21.
    func contrast(with other: OKLCH) -> Double {
        func luminance(_ colour: OKLCH) -> Double {
            let v = colour.linearRGB.map { min(1, max(0, $0)) }
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
        }
        let a = luminance(self), b = luminance(other)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    var ink: OKLCH { contrast(with: .darkInk) >= contrast(with: .lightInk) ? .darkInk : .lightInk }
}
