import Foundation

/// The rules behind the day timeline. Pure, so they are tested without the app.
public enum TimelineDay {

    // MARK: - Plans

    /// Whether a plan falls on `day` (yyyy-MM-dd). `weekday` is Calendar's 1 = Sunday … 7 = Saturday; a mask
    /// of 0 means once.
    public static func isPlanned(on day: String, weekday: Int, planDay: String, weekdayMask: Int) -> Bool {
        guard weekdayMask != 0 else { return day == planDay }
        return day >= planDay && weekdayMask & (1 << (weekday - 1)) != 0
    }

    // MARK: - Journal

    /// The day whose journal an entry belongs to: the morning after it. The day turns at 04:00, so a drink
    /// at 01:00 still counts towards the night that follows it.
    public static func journalDate(for entry: Date, calendar: Calendar = .current) -> Date {
        let evening = calendar.startOfDay(for: calendar.date(byAdding: .hour, value: -4, to: entry) ?? entry)
        return calendar.date(byAdding: .day, value: 1, to: evening) ?? evening
    }

    /// The starter question an entry answers with yes, if any. Never a "no": an empty timeline says nothing.
    public static func journalQuestion(kind: TimelineKind, name: String?, start: Date,
                                       calendar: Calendar = .current) -> String? {
        let hour = calendar.component(.hour, from: start)
        func from(_ evening: Int) -> Bool { hour >= evening || hour < 4 }
        switch kind {
        case .alcohol: return "Did you drink any alcohol?"
        case .sauna: return "Did you use a sauna?"
        case .coffee, .tea: return from(16) ? "Did you have caffeine late in the day?" : nil
        case .meal: return from(21) ? "Did you eat close to bedtime?" : nil
        case .reading: return from(20) ? "Did you read before bed?" : nil
        case .supplement, .medication:
            let name = name?.lowercased() ?? ""
            return name.contains("magnes") || name.contains("магни") ? "Did you take magnesium?" : nil
        default: return nil
        }
    }

    // MARK: - Quick add

    /// What was logged before, most used first. Ties go to the newest, and `defaults` fill the rest.
    public static func quickAdds<Item: Hashable>(_ history: [Item], defaults: [Item], limit: Int = 4) -> [Item] {
        var counts: [Item: (uses: Int, newest: Int)] = [:]
        for (index, item) in history.enumerated() {
            counts[item] = ((counts[item]?.uses ?? 0) + 1, index)
        }
        let used = counts.filter { $0.value.uses > 1 }
            .sorted { ($0.value.uses, $0.value.newest) > ($1.value.uses, $1.value.newest) }.map(\.key)
        return Array((used + defaults.filter { !used.contains($0) }).prefix(limit))
    }

    // MARK: - The day bar

    /// Overlapping or touching spans as one, clipped to the day.
    public static func merged(_ spans: [ClosedRange<Date>], in day: DateInterval) -> [DateInterval] {
        var out: [DateInterval] = []
        for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let start = max(span.lowerBound, day.start), end = min(span.upperBound, day.end)
            guard end > start else { continue }
            if let last = out.last, start <= last.end {
                out[out.count - 1] = DateInterval(start: last.start, end: max(last.end, end))
            } else {
                out.append(DateInterval(start: start, end: end))
            }
        }
        return out
    }

    /// Empty stretches of at least `minimum` between entries, where one can be added.
    /// `busy` need not be sorted. The stretch ends at `until`: now, or the end of a past day.
    public static func gaps(_ busy: [ClosedRange<Date>], from: Date, until: Date,
                            minimum: TimeInterval = 2 * 3600) -> [DateInterval] {
        var out: [DateInterval] = [], cursor = from
        for span in busy.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let next = min(span.lowerBound, until)
            if next.timeIntervalSince(cursor) >= minimum { out.append(DateInterval(start: cursor, end: next)) }
            cursor = max(cursor, span.upperBound)
        }
        if until.timeIntervalSince(cursor) >= minimum { out.append(DateInterval(start: cursor, end: until)) }
        return out
    }
}
