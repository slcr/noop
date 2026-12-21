import SwiftUI
import StrandDesign

/// The focused "log today" screen behind the journal quick action, the Today journal widget and the
/// home-screen shortcut: the day's timeline, or journal answers, mood check-in and caffeine, without the rest of Insights
/// (experiments, rankings, relationships) underneath. Reads only what the journal card needs, so it
/// opens instantly instead of running Insights' full-history load.
struct JournalScreen: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var router: NavRouter

    @State private var importedQuestions: [String] = []
    @State private var answers: [String: Bool] = [:]
    @State private var numeric: [String: Double] = [:]
    /// -1 = tomorrow, 0 = today, 1… = days back (same convention as the Insights journal card).
    @State private var dayOffset = 0

    private enum Page: String, CaseIterable { case timeline, journal }
    @AppStorage("journal.page") private var page = Page.timeline

    var body: some View {
        ScreenScaffold(title: "Journal", subtitle: "How the day went, in a few taps.",
                       topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                SegmentedPillControl(Page.allCases, selection: $page, fillsAvailableWidth: true) {
                    $0 == .timeline ? String(localized: "Timeline") : String(localized: "Journal")
                }
                switch page {
                case .timeline:
                    DayTimeline(dayOffset: $dayOffset) { page = .journal }
                case .journal:
                    JournalLogCard(importedQuestions: importedQuestions,
                                   answers: answers,
                                   numericAnswers: numeric,
                                   dayOffset: $dayOffset,
                                   showsHeader: false,
                                   onChanged: { Task { await reloadAfterChange() } })
                    MindSection()
                    CaffeineLogCard()
                }
            }
        }
        .task {
            // #656: honour a day the Today journal widget deep-linked to, consumed once on arrival.
            if let day = router.pendingJournalDayOffset {
                dayOffset = day
                page = .journal
                router.pendingJournalDayOffset = nil
            }
            importedQuestions = await Self.importedQuestions(repo)
            await loadDay()
        }
        // The timeline can go to any day, and its entries can answer a question.
        .onChangeCompat(of: page) { page in
            guard page == .journal else { return }
            dayOffset = min(6, max(-1, dayOffset))
            Task { await loadDay() }
        }
    }

    private func loadDay() async {
        let key = Repository.localDayKey(
            Calendar.current.date(byAdding: .day, value: -dayOffset, to: Date()) ?? Date())
        async let a = repo.nativeJournalAnswers(day: key)
        async let n = repo.nativeJournalNumeric(day: key)
        answers = await a
        numeric = await n
    }

    /// Re-reads the selected day and drops Insights' remount cache, so the next Insights visit ranks
    /// with the answers just logged here instead of restoring its pre-change snapshot (#833).
    private func reloadAfterChange() async {
        repo.insightsLoadedSeq = -1
        await loadDay()
    }

    /// Distinct imported question strings, first-seen order, so the catalog adopts the export's wording.
    private static func importedQuestions(_ repo: Repository) async -> [String] {
        var seen = Set<String>()
        return await repo.importedJournalEntries().map(\.question).filter { seen.insert($0).inserted }
    }
}
