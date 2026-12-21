import Foundation

/// The pages that carry a short note from the coach.
enum CoachPage: String, Codable, CaseIterable, Identifiable {
    case sleep, recovery, stress, fitness, bodyAge
    var id: String { rawValue }

    /// The page a metric's detail screen stands for.
    init?(metric key: String) {
        switch key {
        case HeroRingMetric.charge: self = .recovery
        case "fitness_age", "vo2max_est": self = .fitness
        default: return nil
        }
    }

    /// The row's text before there is a note.
    var invitation: String {
        switch self {
        case .sleep: return String(localized: "Ask the coach about your sleep")
        case .recovery: return String(localized: "Ask the coach about your recovery")
        case .stress: return String(localized: "Ask the coach about your stress")
        case .fitness: return String(localized: "Ask the coach about your fitness")
        case .bodyAge: return String(localized: "Ask the coach about your Body Age")
        }
    }

    var instruction: String {
        let subject = switch self {
        case .sleep: "last night's sleep and the pattern of the last two weeks"
        case .recovery: "today's recovery (charge, HRV, resting heart rate) and what drove it"
        case .stress: "how loaded the body is today and what would ease it"
        case .fitness: "cardio fitness and the training behind it"
        case .bodyAge: "Body Age and the one habit most worth changing"
        }
        return """
        Write one note about \(subject), based only on the data above. At most two short sentences and 40 words, \
        plain text without headings, lists or greeting. Name the one number that matters and one thing to do. \
        If the data does not cover this, say in one sentence what is missing.
        """
    }
}

/// A note as stored on the device.
struct CoachNote: Codable, Equatable {
    var page: CoachPage
    /// Local day it was written. A note is for its day; the next one asks again.
    var day: String
    var text: String
    /// Exactly what was sent to write it.
    var reviewed: String
}

enum CoachNoteStore {
    private static let key = "coach.notes.v1"

    static func load(_ defaults: UserDefaults = .standard) -> [CoachPage: CoachNote] {
        let list = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([CoachNote].self, from: $0) } ?? []
        return Dictionary(list.map { ($0.page, $0) }, uniquingKeysWith: { _, last in last })
    }

    static func save(_ notes: [CoachPage: CoachNote], _ defaults: UserDefaults = .standard) {
        let list = notes.values.sorted { $0.page.rawValue < $1.page.rawValue }
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
    }
}
