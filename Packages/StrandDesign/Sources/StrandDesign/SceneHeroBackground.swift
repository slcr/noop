import SwiftUI

/// Maps a local hour to one of the six photographs of the same lake. The photographs live in the app's
/// `DayScenes.xcassets`; `docs/day-scene-prompts.md` has their prompts.
public enum DayCycleScene {
    /// The asset name for a given hour. Any value is safe: it wraps into 0...23.
    public static func assetName(hour: Int) -> String {
        switch wrapped(hour) {
        case 5, 6:    return "sceneDawn"
        case 7...9:   return "sceneMorning"
        case 10...16: return "sceneDay"
        case 17, 18:  return "sceneSunset"
        case 19, 20:  return "sceneDusk"
        default:      return "sceneNight"
        }
    }

    /// Whether the hour's sky is dark, so text straight on it has to be white in light mode too.
    public static func isDark(hour: Int) -> Bool {
        !(5...18).contains(wrapped(hour))
    }

    private static func wrapped(_ hour: Int) -> Int { ((hour % 24) + 24) % 24 }
}

/// The hour's photograph across the top of a screen. It fades into the canvas before the dashboard cards.
public struct SceneScreenBackground: View {
    private let hour: Int
    private let height: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(hour: Int = Calendar.current.component(.hour, from: Date()), height: CGFloat = 600) {
        self.hour = hour
        self.height = height
    }

    public var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                Image(DayCycleScene.assetName(hour: hour))
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
            // Dark mode writes in white, which a daylight sky would swallow.
            .overlay(Color.black.opacity(colorScheme == .dark && !DayCycleScene.isDark(hour: hour) ? 0.4 : 0))
            .overlay(AtmosphericGrainOverlay(fadesBottom: false))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipped()
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0.0),
                        .init(color: .white, location: 0.5),
                        .init(color: .white.opacity(0.4), location: 0.75),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Fine, static film-grain texture tiled once over skies and hero photographs.
///
/// Built once per process as a 128×128 premultiplied RGBA speckle tile (alternating faint black and
/// white micro-speckles), so it composites in a single standard alpha pass with no `.overlay` blend
/// cost, no timers, and zero per-frame CPU work.
public struct AtmosphericGrainOverlay: View {
    public var opacity: Double?
    public var fadesBottom: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(opacity: Double? = nil, fadesBottom: Bool = true) {
        self.opacity = opacity
        self.fadesBottom = fadesBottom
    }

    private static let tile: CGImage? = {
        let size = 128
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in 0..<(size * size) {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            let sample = Int(z >> 56) // 0...255
            let delta = sample - 128
            let alpha = UInt8(min(255, abs(delta) * 2))
            let shade: UInt8 = delta >= 0 ? alpha : 0 // premultiplied white (alpha) or black (0)
            let base = i * 4
            bytes[base] = shade
            bytes[base + 1] = shade
            bytes[base + 2] = shade
            bytes[base + 3] = alpha
        }
        let data = Data(bytes)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }()

    public var body: some View {
        if let tile = Self.tile {
            let effectiveOpacity = opacity ?? (colorScheme == .dark ? 0.065 : 0.055)
            let grain = Image(decorative: tile, scale: 2.0)
                .resizable(resizingMode: .tile)
                .opacity(effectiveOpacity)
            Group {
                if fadesBottom {
                    grain.mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white, location: 0.45),
                                .init(color: .clear, location: 0.92),
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                } else {
                    grain
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
