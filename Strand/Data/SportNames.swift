import Foundation

/// The name a sport is SHOWN under. Stored names stay English everywhere (they are the key for history,
/// filters and exports), so only text on screen goes through here. Translations live in their own table,
/// `Sports.xcstrings`, keyed by the lowercased English name: "Running" in the main catalog already means
/// "the session is running".
enum SportNames {
    static func title(_ name: String) -> String {
        let key = name.lowercased()
        let shown = Bundle.main.localizedString(forKey: key, value: name, table: "Sports")
        return shown == key ? name : shown
    }
}
