import Foundation

/// The suggested questions offered when a Coach thread is empty (#1862).
///
/// Extracted from `CoachView` so the Today launcher sheet and the full screen offer the SAME four
/// prompts. Two hardcoded lists would have drifted the moment either was edited, and the launcher's
/// whole purpose is to be a shortcut into the screen rather than a second, subtly different Coach.
///
/// The strings are unchanged and keep their existing String Catalog keys, so nothing needs retranslating.
enum CoachPrompts {
    static let suggestions: [String] = [
        String(localized: "How's my charge trending?"),
        String(localized: "What should today's training look like?"),
        String(localized: "Analyse my sleep"),
        String(localized: "Why am I run down?"),
        workout,
    ]

    static let workout = String(localized: "Create a workout for today with my equipment")

    /// `CoachSuggestions` lives in a package without the app's String Catalog, so it returns English
    /// keys and the app translates them here. Each case is a literal so the catalog keeps the key.
    static func localized(_ key: String) -> String {
        switch key {
        case "How's my recovery trending this week?": String(localized: "How's my recovery trending this week?")
        case "What should today's training look like?": String(localized: "What should today's training look like?")
        case "Analyse my sleep": String(localized: "Analyse my sleep")
        case "Why am I run down?": String(localized: "Why am I run down?")
        case "Active recovery only today — what should I do?":
            String(localized: "Active recovery only today — what should I do?")
        case "Quality over volume today — plan my session":
            String(localized: "Quality over volume today — plan my session")
        case "Green light — how hard can I push today?":
            String(localized: "Green light — how hard can I push today?")
        case "Why is my HRV trending down?": String(localized: "Why is my HRV trending down?")
        case "I slept poorly — how do I recover today?":
            String(localized: "I slept poorly — how do I recover today?")
        case "Have I done enough today, or push more?":
            String(localized: "Have I done enough today, or push more?")
        default: key
        }
    }
}
