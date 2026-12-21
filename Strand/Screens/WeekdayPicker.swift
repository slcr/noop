import SwiftUI
import StrandDesign

/// Weekdays as the workout plan stores them: bit 0 is Sunday (`LiftProgramRow.weekdayMask`), shown in the
/// order the user's calendar starts the week.
enum PlanWeekdays {
    static func ordered(_ calendar: Calendar = .current) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    private static var symbols: DateFormatter {
        let f = DateFormatter()
        f.locale = AppLanguage.activeLocale
        return f
    }

    static func letter(_ weekday: Int) -> String { symbols.shortStandaloneWeekdaySymbols[weekday - 1] }
    static func name(_ weekday: Int) -> String { symbols.standaloneWeekdaySymbols[weekday - 1] }

    static func contains(_ mask: Int, _ weekday: Int) -> Bool { mask & (1 << (weekday - 1)) != 0 }

    /// "Mon, Wed, Fri", or nil when nothing is planned.
    static func summary(_ mask: Int) -> String? {
        let days = ordered().filter { contains(mask, $0) }
        return days.isEmpty ? nil : days.map(letter).joined(separator: ", ")
    }

    static func today(_ now: Date = Date()) -> Int { Calendar.current.component(.weekday, from: now) }
}

/// Seven round toggles, one per weekday.
struct WeekdayPicker: View {
    @Binding var mask: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(PlanWeekdays.ordered(), id: \.self) { day in
                let on = PlanWeekdays.contains(mask, day)
                Button { mask ^= 1 << (day - 1) } label: {
                    Text(PlanWeekdays.letter(day))
                        .font(StrandFont.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(on ? StrandPalette.onAccent : StrandPalette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Circle().fill(on ? StrandPalette.accent : NoopVisualStyle.inset))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PlanWeekdays.name(day))
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
    }
}
