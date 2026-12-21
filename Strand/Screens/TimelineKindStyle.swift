import SwiftUI
import StrandAnalytics
import StrandDesign

/// Name, icon and colour of each kind, the same in the chips, the list, the sheet and reminders.
extension TimelineKind {
    var title: String {
        switch self {
        case .water: return String(localized: "Water")
        case .coffee: return String(localized: "Coffee")
        case .tea: return String(localized: "Tea")
        case .meal: return String(localized: "Meal")
        case .supplement: return String(localized: "Supplement")
        case .medication: return String(localized: "Medication")
        case .alcohol: return String(localized: "Alcohol")
        case .sauna: return String(localized: "Sauna")
        case .coldPlunge: return String(localized: "Cold plunge")
        case .stretching: return String(localized: "Stretching")
        case .meditation: return String(localized: "Meditation")
        case .reading: return String(localized: "Reading")
        case .massage: return String(localized: "Massage")
        case .walk: return String(localized: "Walk")
        case .other: return String(localized: "Something else")
        }
    }

    var symbol: String {
        switch self {
        case .water: return "drop.fill"
        case .coffee: return "cup.and.saucer.fill"
        case .tea: return "leaf.fill"
        case .meal: return "fork.knife"
        case .supplement: return "pills.fill"
        case .medication: return "cross.case.fill"
        case .alcohol: return "wineglass.fill"
        case .sauna: return "flame.fill"
        case .coldPlunge: return "snowflake"
        case .stretching: return "figure.flexibility"
        case .meditation: return "brain.head.profile"
        case .reading: return "book.fill"
        case .massage: return "hand.raised.fill"
        case .walk: return "figure.walk"
        case .other: return "pencil"
        }
    }

    var tint: Color {
        switch self {
        case .water, .coldPlunge, .walk: return StrandPalette.metricCyan
        case .coffee, .sauna, .massage: return ScoreRamp.effort.tip
        case .tea, .stretching: return ScoreRamp.recovery.tip
        case .meal: return StrandPalette.metricAmber
        case .supplement, .meditation, .reading: return StrandPalette.metricPurple
        case .medication, .alcohol: return StrandPalette.metricRose
        case .other: return StrandPalette.textSecondary
        }
    }

    /// Kinds that last a while, and how long at first. The others are a moment.
    var usualMinutes: Int? {
        switch self {
        case .sauna: return 30
        case .coldPlunge: return 5
        case .stretching, .meditation: return 15
        case .reading, .walk: return 30
        case .massage: return 60
        default: return nil
        }
    }

    /// Whether a name adds anything beside the kind.
    var takesName: Bool {
        switch self {
        case .meal, .supplement, .medication, .alcohol, .other: return true
        default: return false
        }
    }

    static func volume(_ ml: Double) -> String { "\(Int(ml.rounded())) ml" }

    static func duration(_ seconds: Double) -> String {
        Duration.seconds((seconds / 60).rounded() * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(AppClock.formattingLocale))
    }
}

extension TimelineDraft {
    var title: String {
        let name = self.name.flatMap { $0.isEmpty ? nil : $0.prefix(1).uppercased() + $0.dropFirst() } ?? kind.title
        return count > 1 ? "\(count) × \(name)" : name
    }

    var amount: String? {
        if let millilitres { return TimelineKind.volume(millilitres * Double(count)) }
        if let milligrams { return "\(milligrams.formatted(.number.precision(.fractionLength(0...1)))) mg" }
        return nil
    }

    var timeText: String {
        let clock = AppClock.hourMinuteFormatter()
        return end.map { "\(clock.string(from: start)) – \(clock.string(from: $0))" } ?? clock.string(from: start)
    }

    /// The drink whose typical amount a coffee or tea is logged with.
    var caffeineDrink: CaffeineDrink {
        let name = self.name?.lowercased() ?? ""
        if let exact = CaffeineDrink.allCases.first(where: { $0.title.lowercased() == name }) { return exact }
        if kind == .tea { return name.contains("green") || name.contains("grün") || name.contains("matcha") ? .greenTea : .blackTea }
        if name.contains("espress") { return .espresso }
        return ["cappuccino", "latte", "macchiato", "flat white"].contains(where: name.contains) ? .cappuccino : .coffee
    }
}

/// The tinted circle an entry carries everywhere. A plan is an open, dashed one.
struct TimelineGlyph: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 38
    var planned = false

    var body: some View {
        Image(icon: symbol)
            .font(StrandFont.glyph(size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background {
                // Opaque first, so the line behind the row does not show through.
                Circle().fill(StrandPalette.surfaceRaised)
                Circle().fill(tint.opacity(planned ? 0 : 0.15))
                if planned { Circle().strokeBorder(tint.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])) }
            }
            .accessibilityHidden(true)
    }
}
