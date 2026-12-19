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
