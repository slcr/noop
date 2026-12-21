import Foundation
import StrandAnalytics

/// What the strap cannot measure and the user told us, for Body Age. Kept in plain defaults on this
/// device. Each question can stay unanswered, and then it is no factor at all.
struct LifestyleAnswers: Codable, Equatable {
    /// Minutes of strength training in a usual week.
    var strengthMinutes: Double?
    /// Drinks in a usual week.
    var drinksPerWeek: Double?
    var smoking: VitalityEngine.Smoking?

    var isEmpty: Bool { self == LifestyleAnswers() }

    /// Fills in or takes back whole questions: `other` decides which ones are answered, and a question
    /// answered in both keeps the value it has here.
    fileprivate func matching(_ other: LifestyleAnswers) -> LifestyleAnswers {
        LifestyleAnswers(strengthMinutes: other.strengthMinutes.map { strengthMinutes ?? $0 },
                         drinksPerWeek: other.drinksPerWeek.map { drinksPerWeek ?? $0 },
                         smoking: other.smoking.map { smoking ?? $0 })
    }

    /// Every set of answers with the first Saturday it counts for, oldest first. The questions ask about a
    /// usual week, so a first answer holds for all weeks; changing it later counts from then on. Otherwise
    /// answering would look like a jump in the body.
    struct Log: Codable, Equatable {
        struct Entry: Codable, Equatable { var from: String; var answers: LifestyleAnswers }
        var entries: [Entry] = []

        var latest: LifestyleAnswers { entries.last?.answers ?? LifestyleAnswers() }

        func on(_ saturday: String) -> LifestyleAnswers {
            entries.last { $0.from <= saturday }?.answers ?? LifestyleAnswers()
        }

        mutating func set(_ answers: LifestyleAnswers, from saturday: String) {
            entries.removeAll { $0.from >= saturday }
            if entries.isEmpty { entries = [Entry(from: "", answers: answers)] }
            entries = entries.map { Entry(from: $0.from, answers: $0.answers.matching(answers)) }
            if latest != answers { entries.append(Entry(from: saturday, answers: answers)) }
        }
    }

    static let key = "bodyAge.answers"

    static func stored(_ d: UserDefaults = .standard) -> Log {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(Log.self, from: $0) } ?? Log()
    }

    /// Saves the answers from the week Body Age currently shows onward.
    @MainActor
    static func save(_ answers: LifestyleAnswers, today: String, _ d: UserDefaults = .standard) {
        var log = stored(d)
        guard answers != log.latest else { return }
        log.set(answers, from: IntelligenceEngine.saturdayKey(onOrBefore: today))
        d.set(try? JSONEncoder().encode(log), forKey: key)
    }
}

extension VitalityEngine.Smoking {
    var title: String {
        switch self {
        case .never: String(localized: "Never")
        case .quitLongAgo: String(localized: "Quit 10+ years ago")
        case .quit: String(localized: "Quit under 10 years ago")
        case .light: String(localized: "Up to 10 a day")
        case .heavy: String(localized: "More than 10 a day")
        }
    }
}
