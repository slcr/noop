import Foundation
import UserNotifications
import StrandAnalytics
import WhoopStore
import StrandDesign

/// One row of the day timeline, wherever it is stored.
struct TimelineItem: Identifiable, Equatable {
    enum Source: Equatable {
        case entry(String), water(UUID), caffeine(UUID, imported: Bool)
        case plan(TimelinePlanRow)
        case workout, sleep
    }

    var id: String
    var source: Source
    var title: String
    var detail: String?
    /// nil for what the strap recorded.
    var kind: TimelineKind?
    var symbol: String
    var start: Date
    var end: Date?
    /// What the entry sheet edits. nil where another screen owns the row.
    var draft: TimelineDraft?

    var isPlan: Bool { if case .plan = source { true } else { false } }
    /// Imported caffeine comes back with the next Health sync, so it cannot be edited here.
    var isEditable: Bool { draft != nil }
}

/// What the user is about to log or change.
struct TimelineDraft: Equatable {
    var kind: TimelineKind = .water
    var name: String?
    var count = 1
    var millilitres: Double?
    var milligrams: Double?
    var start = Date()
    var end: Date?

    init(kind: TimelineKind, name: String? = nil, start: Date = Date()) {
        self.kind = kind
        self.name = name
        self.start = start
    }

    init(_ parsed: TimelineEntryParser.Parsed) {
        self.init(kind: parsed.kind, name: parsed.name, start: parsed.start)
        count = parsed.count
        millilitres = parsed.millilitres
        milligrams = parsed.milligrams
        end = parsed.end
    }

    init(_ plan: TimelinePlanRow, on day: Date) {
        self.init(kind: TimelineKind(rawValue: plan.kind) ?? .other, name: plan.name,
                  start: Calendar.current.date(bySettingHour: plan.minute / 60, minute: plan.minute % 60, second: 0, of: day) ?? day)
        count = plan.count
        millilitres = plan.millilitres
        milligrams = plan.milligrams
        end = plan.durationMin.map { start.addingTimeInterval(Double($0) * 60) }
    }
}

/// A quick-add chip: what it is, without a time.
struct TimelineQuickAdd: Hashable {
    var kind: TimelineKind
    var name: String?
}

struct TimelineSnapshot: Equatable {
    var day: DateInterval
    /// Oldest first, plans in between at their time.
    var items: [TimelineItem]
    var asleep: [DateInterval]
    /// Time asleep in the day's main night and naps, in minutes.
    var asleepMinutes: Double?
    /// The day's journal answers that were "yes", as short labels.
    var journal: [String]
    var quickAdds: [TimelineQuickAdd]
}

extension Repository {
    /// Notes value on a journal answer the timeline wrote, so it can be taken back with its entry. An answer
    /// given by hand has no such mark and is never touched.
    static let timelineJournalMark = "timeline"

    // MARK: - Reading

    func timeline(day: Date) async -> TimelineSnapshot? {
        guard let store = await storeHandle() else { return nil }
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return nil }
        let key = Repository.localDayKey(interval.start)
        let from = Int(interval.start.timeIntervalSince1970), to = Int(interval.end.timeIntervalSince1970)
        let entries = (try? await store.timelineEntries(from: from, to: to)) ?? []
        let plans = (try? await store.timelinePlans()) ?? []
        let done = Set(((try? await store.timelinePlansDone(day: key)) ?? []).map(\.planId))
        let weekday = calendar.component(.weekday, from: interval.start)
        let sessions = await allSleepSessions(days: max(2, (calendar.dateComponents([.day], from: interval.start, to: Date()).day ?? 0) + 3))
        let workouts = await workoutRows().filter { $0.startTs >= from && $0.startTs < to }

        func date(_ ts: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(ts)) }
        var items = entries.filter { $0.startTs >= from }.map(Self.item)
        items += hydrationEntries(day: key).map { entry in
            var draft = TimelineDraft(kind: .water, start: entry.loggedAt)
            draft.millilitres = Double(entry.amountMl)
            return TimelineItem(id: "water:\(entry.id)", source: .water(entry.id), title: TimelineKind.water.title,
                                detail: TimelineKind.volume(Double(entry.amountMl)), kind: .water,
                                symbol: TimelineKind.water.symbol, start: entry.loggedAt, draft: draft)
        }
        items += CaffeineLogStore.shared.intakes.filter { interval.contains($0.at) && $0.at < interval.end }.map { intake in
            let kind: TimelineKind = intake.drink == .blackTea || intake.drink == .greenTea ? .tea : .coffee
            var draft = TimelineDraft(kind: kind, name: intake.drink?.title, start: intake.at)
            draft.milligrams = intake.drink == nil ? intake.mg : nil
            return TimelineItem(id: "caffeine:\(intake.id)", source: .caffeine(intake.id, imported: intake.isImported),
                                title: intake.drink?.title ?? String(localized: "Caffeine"),
                                detail: intake.mg.map { "\(Int($0.rounded())) mg" }, kind: kind,
                                symbol: intake.drink?.symbol ?? kind.symbol, start: intake.at,
                                draft: intake.isImported ? nil : draft)
        }
        items += plans.filter {
            !done.contains($0.id) && TimelineDay.isPlanned(on: key, weekday: weekday, planDay: $0.day, weekdayMask: $0.weekdayMask)
        }.map { plan in
            let draft = TimelineDraft(plan, on: interval.start)
            return TimelineItem(id: "plan:\(plan.id)", source: .plan(plan), title: draft.title, detail: draft.amount,
                                kind: draft.kind, symbol: draft.kind.symbol, start: draft.start, end: draft.end, draft: draft)
        }
        items += workouts.map { row in
            TimelineItem(id: "workout:\(row.source):\(row.startTs)", source: .workout,
                         title: WorkoutSource.displaySport(row.classifiedSport),
                         detail: TimelineKind.duration(row.durationS ?? Double(row.endTs - row.startTs)),
                         symbol: sportSymbol(row.classifiedSport), start: date(row.startTs), end: date(row.endTs))
        }
        // A night belongs to the morning it ends in, like everywhere else in the app.
        let nights = sessions.filter { $0.endTs > from && $0.endTs <= to }
        let asleepMinutes = days.last { $0.day == key }?.totalSleepMin
        let main = nights.max { $0.endTs - $0.effectiveStartTs < $1.endTs - $1.effectiveStartTs }?.startTs
        items += nights.map { night in
            let start = date(night.effectiveStartTs), end = date(night.endTs)
            return TimelineItem(id: "sleep:\(night.startTs)", source: .sleep,
                                title: end.timeIntervalSince(start) < 3 * 3600 ? String(localized: "Nap") : String(localized: "Sleep"),
                                // Time asleep, the number the Sleep tab shows, not time in bed.
                                detail: night.startTs == main ? asleepMinutes.map { TimelineKind.duration($0 * 60) } : nil,
                                symbol: "moon.zzz.fill",
                                start: start, end: end)
        }
        let answers = await nativeJournalAnswers(day: key)
        return TimelineSnapshot(
            day: interval, items: items.sorted { ($0.start, $0.id) < ($1.start, $1.id) },
            asleep: TimelineDay.merged(sessions.map { date($0.effectiveStartTs)...date(max($0.endTs, $0.effectiveStartTs)) }, in: interval),
            asleepMinutes: asleepMinutes,
            journal: answers.filter(\.value).keys.sorted().map { JournalCatalogStore.starterLabel(for: $0) ?? $0 },
            quickAdds: await timelineQuickAdds(store))
    }

    private static func item(_ row: TimelineEntryRow) -> TimelineItem {
        let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
        var draft = TimelineDraft(kind: TimelineKind(rawValue: row.kind) ?? .other, name: row.name, start: start)
        draft.count = row.count
        draft.milligrams = row.milligrams
        draft.end = row.endTs.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return TimelineItem(id: "entry:\(row.id)", source: .entry(row.id), title: draft.title,
                            detail: draft.end.map { TimelineKind.duration($0.timeIntervalSince(start)) } ?? draft.amount,
                            kind: draft.kind, symbol: draft.kind.symbol, start: start, end: draft.end, draft: draft)
    }

    /// The chips: what was logged at least twice in the last four weeks, then water, coffee and a meal.
    private func timelineQuickAdds(_ store: WhoopStore) async -> [TimelineQuickAdd] {
        let now = Date(), since = now.addingTimeInterval(-28 * 86_400)
        var history = ((try? await store.timelineEntries(from: Int(since.timeIntervalSince1970),
                                                         to: Int(now.timeIntervalSince1970))) ?? [])
            .map { (Date(timeIntervalSince1970: TimeInterval($0.startTs)),
                    TimelineQuickAdd(kind: TimelineKind(rawValue: $0.kind) ?? .other, name: $0.name)) }
        history += CaffeineLogStore.shared.intakes.filter { $0.at >= since && !$0.isImported }.map { intake in
            let tea = intake.drink == .blackTea || intake.drink == .greenTea
            let name = intake.drink == .coffee ? nil : intake.drink?.title
            return (intake.at, TimelineQuickAdd(kind: tea ? .tea : .coffee, name: name))
        }
        for back in 0..<28 {
            let day = Repository.localDayKey(now.addingTimeInterval(-Double(back) * 86_400))
            history += hydrationEntries(day: day).map { ($0.loggedAt, TimelineQuickAdd(kind: .water)) }
        }
        return TimelineDay.quickAdds(history.sorted { $0.0 < $1.0 }.map(\.1),
                                     defaults: [.init(kind: .water), .init(kind: .coffee), .init(kind: .meal), .init(kind: .sauna)])
    }

    // MARK: - Writing

    /// Logs a draft where its kind lives and returns the row ids. Several coffees are several intakes,
    /// because each one decays on its own.
    @discardableResult
    func logTimeline(_ draft: TimelineDraft) async -> [String] {
        guard let store = await storeHandle() else { return [] }
        let refs: [String]
        switch draft.kind {
        case .water:
            let key = Repository.localDayKey(draft.start)
            let size = draft.millilitres ?? Double(UserDefaults.standard.object(forKey: HydrationStore.customSizeKey) as? Int
                                                   ?? HydrationGoal.cupML)
            let before = Set(hydrationEntries(day: key).map(\.id))
            await logHydration(amountMl: Int(size.rounded()) * draft.count, day: key, at: draft.start)
            refs = hydrationEntries(day: key).filter { !before.contains($0.id) }.map { "water:\($0.id)" }
        case .coffee, .tea:
            let drink = draft.caffeineDrink
            refs = (0..<draft.count).map { _ in "caffeine:\(CaffeineLogStore.shared.log(drink, at: draft.start))" }
        default:
            let row = TimelineEntryRow(kind: draft.kind.rawValue, name: draft.name, count: draft.count,
                                       milligrams: draft.milligrams, startTs: Int(draft.start.timeIntervalSince1970),
                                       endTs: draft.end.map { Int($0.timeIntervalSince1970) })
            do { try await store.upsertTimelineEntry(row) } catch { return [] }
            refs = ["entry:\(row.id)"]
        }
        await syncTimelineJournal(draft)
        return refs
    }

    func removeTimeline(_ item: TimelineItem) async {
        guard let store = await storeHandle(), let draft = item.draft else { return }
        switch item.source {
        case .entry(let id): try? await store.deleteTimelineEntry(id: id)
        case .water(let id): await deleteHydrationEntry(id: id, day: Repository.localDayKey(item.start))
        case .caffeine(let id, _): CaffeineLogStore.shared.remove(id)
        case .plan(let plan):
            try? await store.deleteTimelinePlan(id: plan.id)
            await rescheduleTimelineReminders()
            return
        case .workout, .sleep: return
        }
        try? await store.clearTimelinePlanDone(ref: item.id)
        await syncTimelineJournal(draft)
    }

    /// Changes an entry by logging it anew, keeping the plan it ticked off.
    func replaceTimeline(_ item: TimelineItem, with draft: TimelineDraft) async {
        guard let store = await storeHandle() else { return }
        let day = Repository.localDayKey(item.start)
        let tick = ((try? await store.timelinePlansDone(day: day)) ?? []).first { $0.ref == item.id }
        guard let ref = await logTimeline(draft).first else { return }
        await removeTimeline(item)
        if let tick { try? await store.markTimelinePlanDone(.init(planId: tick.planId, day: tick.day, ref: ref)) }
    }

    /// Ticks a plan off: logs it at its planned time, or as finished now when it is done early.
    func completeTimelinePlan(_ item: TimelineItem) async {
        guard let store = await storeHandle(), case .plan(let plan) = item.source, var draft = item.draft else { return }
        let day = Repository.localDayKey(item.start)
        let now = Date()
        if (draft.end ?? draft.start) > now {
            let length = draft.end?.timeIntervalSince(draft.start) ?? 0
            draft.start = now.addingTimeInterval(-length)
            if draft.end != nil { draft.end = now }
        }
        guard let ref = await logTimeline(draft).first else { return }
        try? await store.markTimelinePlanDone(.init(planId: plan.id, day: day, ref: ref))
    }

    func saveTimelinePlan(_ plan: TimelinePlanRow) async {
        guard let store = await storeHandle() else { return }
        try? await store.upsertTimelinePlan(plan)
        await rescheduleTimelineReminders()
    }

    func rescheduleTimelineReminders() async {
        guard let store = await storeHandle(), let plans = try? await store.timelinePlans() else { return }
        await TimelineReminders.schedule(plans)
    }

    // MARK: - Journal

    /// Keeps the matching starter question in step with the timeline: "yes" while an entry says so, open
    /// again when the last one is gone.
    private func syncTimelineJournal(_ draft: TimelineDraft) async {
        guard let store = await storeHandle(),
              let question = TimelineDay.journalQuestion(kind: draft.kind, name: draft.name, start: draft.start) else { return }
        let morning = TimelineDay.journalDate(for: draft.start)
        let day = Repository.localDayKey(morning)
        let norm = JournalCatalogStore.norm(question)
        // The export's exact wording, so logged and imported days stay one behaviour.
        let stored = await importedJournalEntries().map(\.question).first { JournalCatalogStore.norm($0) == norm } ?? question
        let existing = ((try? await store.journalEntries(deviceId: Self.journalDeviceId, from: day, to: day)) ?? [])
            .first { JournalCatalogStore.norm($0.question) == norm }
        let stillLogged = await timelineAnswers(question, morning: morning, store: store)
        if stillLogged, existing == nil {
            await saveJournalAnswer(day: day, question: stored, answeredYes: true, notes: Self.timelineJournalMark)
        } else if !stillLogged, let existing, existing.notes == Self.timelineJournalMark {
            await clearJournalAnswer(day: day, question: existing.question)
        } else {
            return
        }
        insightsLoadedSeq = -1
    }

    private func timelineAnswers(_ question: String, morning: Date, store: WhoopStore) async -> Bool {
        let calendar = Calendar.current
        guard let to = calendar.date(byAdding: .hour, value: 4, to: morning),
              let from = calendar.date(byAdding: .day, value: -1, to: to) else { return false }
        let rows = (try? await store.timelineEntries(from: Int(from.timeIntervalSince1970),
                                                     to: Int(to.timeIntervalSince1970))) ?? []
        if rows.contains(where: { row in
            let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
            return start >= from && TimelineDay.journalQuestion(kind: TimelineKind(rawValue: row.kind) ?? .other,
                                                                name: row.name, start: start) == question
        }) { return true }
        return CaffeineLogStore.shared.intakes.contains {
            $0.at >= from && $0.at < to && !$0.isImported
                && TimelineDay.journalQuestion(kind: .coffee, name: nil, start: $0.at) == question
        }
    }
}

// MARK: - Reminders

/// Local notifications for plans that ask for one. The notification centre keeps them, so they arrive
/// without the app running.
@MainActor
enum TimelineReminders {
    private static let prefix = "timeline-plan-"

    /// Asks once. False when notifications are switched off for the app.
    static func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied: return false
        default: return true
        }
    }

    static func schedule(_ plans: [TimelinePlanRow], now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let stale = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for plan in plans where plan.remind {
            let content = UNMutableNotificationContent()
            content.title = TimelineDraft(plan, on: now).title
            content.body = String(localized: "Planned for now. Tick it off in your timeline.")
            content.sound = .default
            for (suffix, components) in triggers(plan) {
                let repeats = plan.weekdayMask != 0
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
                guard repeats || trigger.nextTriggerDate() != nil else { continue }
                try? await center.add(UNNotificationRequest(identifier: prefix + plan.id + suffix, content: content, trigger: trigger))
            }
        }
    }

    /// One trigger a weekday, a single daily one for all seven, or the exact date for a one-off.
    nonisolated static func triggers(_ plan: TimelinePlanRow) -> [(suffix: String, components: DateComponents)] {
        var time = DateComponents()
        time.hour = plan.minute / 60
        time.minute = plan.minute % 60
        if plan.weekdayMask == 0 {
            let parts = plan.day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return [] }
            (time.year, time.month, time.day) = (parts[0], parts[1], parts[2])
            return [("", time)]
        }
        if plan.weekdayMask == 0b1111111 { return [("", time)] }
        return (1...7).filter { plan.weekdayMask & (1 << ($0 - 1)) != 0 }.map { weekday in
            var day = time
            day.weekday = weekday
            return ("-\(weekday)", day)
        }
    }
}
