import Foundation
import WhoopStore

// The built-in exercise library: what NOOP can suggest, illustrate and explain.
//
// It is a set of SUGGESTIONS, not a vocabulary the Lift Log depends on. A program line and a logged set
// still store the exercise as free text plus the muscles it was logged under, so anything typed by hand
// keeps working and no entry here can rewrite history. An entry is found again by its name in either
// language (`ExerciseCatalog.match`), which is what gives a program line its picture and instructions.
//
// The texts and the drawings (`ExerciseFigure` in StrandDesign) are NOOP's own. Exercise pictures found
// in public datasets belong to third parties and must not be added here.

/// Something an exercise needs. `bodyweight` is always available.
public enum ExerciseEquipment: String, CaseIterable, Codable, Sendable {
    case bodyweight, wallBars, dumbbells, band, rings, abWheel, pushUpBars, yogaMat, gravelBike
    case bench, kettlebell, pullUpBar
}

/// What an exercise trains, coarse enough to balance a session with.
public enum ExercisePattern: String, CaseIterable, Sendable {
    case squat, hinge, push, pull, core, arms, shoulders, calves, cardio, mobility
    /// A ride outdoors. Never part of a generated plan: nobody leaves the house in the middle of a session.
    case ride
}

/// A text the library ships in English and German; every other language reads the English one.
public struct ExerciseText: Equatable, Sendable {
    public let en: String
    public let de: String
    public init(_ en: String, _ de: String) { self.en = en; self.de = de }

    public func text(_ language: String) -> String { language.hasPrefix("de") ? de : en }
}

public struct CatalogExercise: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: ExerciseText
    public let pattern: ExercisePattern
    public let primary: LiftMuscle
    public let secondary: [LiftMuscle]
    /// Any ONE of these is enough: a goblet squat works with a dumbbell or a kettlebell.
    public let equipment: Set<ExerciseEquipment>
    /// Needed in addition to `equipment`, e.g. the bench of a bench press.
    public let alsoNeeds: Set<ExerciseEquipment>
    /// 1 = suits a beginner, 2 = needs some strength, 3 = hard.
    public let level: Int
    /// Suggested count per set: repetitions, or seconds when `isTimed`.
    public let count: Int
    public let isTimed: Bool
    /// One side at a time: the count is per side, so a set takes twice as long.
    public let perSide: Bool
    public let steps: [ExerciseText]

    public func isAvailable(with owned: Set<ExerciseEquipment>) -> Bool {
        let have = owned.union([.bodyweight])
        return !equipment.isDisjoint(with: have) && alsoNeeds.isSubset(of: have)
    }

    /// The YouTube search for short how-to clips. A search rather than a fixed clip: a single video can
    /// disappear, and nothing is loaded until the user taps the link. `sp` is YouTube's own filter for
    /// videos under four minutes.
    public func videoSearchURL(language: String) -> URL? {
        var parts = URLComponents(string: "https://www.youtube.com/results")
        let suffix = language.hasPrefix("de") ? "richtige Ausführung" : "proper form"
        parts?.queryItems = [URLQueryItem(name: "search_query", value: "\(name.text(language)) \(suffix)"),
                             URLQueryItem(name: "sp", value: "EgIYAQ==")]
        return parts?.url
    }
}

public enum ExerciseCatalog {
    private static let byName: [String: CatalogExercise] = {
        var out: [String: CatalogExercise] = [:]
        for e in all {
            out[key(e.name.en)] = e
            out[key(e.name.de)] = e
        }
        return out
    }()

    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The library entry a free-text exercise name means, or nil for the user's own exercise.
    public static func match(_ name: String) -> CatalogExercise? { byName[key(name)] }

    public static func exercise(_ id: String) -> CatalogExercise? { all.first { $0.id == id } }
}
