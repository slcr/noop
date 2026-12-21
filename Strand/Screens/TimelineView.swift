import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

/// One day in order: sleep, workouts, drinks and everything typed or tapped in here.
struct DayTimeline: View {
    /// Days back from today, negative ahead. Shared with the journal beside it.
    @Binding var dayOffset: Int
    var openJournal: () -> Void

    @EnvironmentObject private var repo: Repository
    @ObservedObject private var caffeine = CaffeineLogStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var snapshot: TimelineSnapshot?
    @State private var typed = ""
    @State private var editor: TimelineEntrySheet.Target?
    @State private var added: [TimelineItem] = []
    @State private var pickingDay = false
    @State private var now = Date()
    @FocusState private var typing: Bool
    private let ticker = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private var day: Date {
        Calendar.current.date(byAdding: .day, value: -dayOffset, to: Calendar.current.startOfDay(for: now)) ?? now
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
            dayHeader
            if let snapshot, snapshot.day.start == day {
                DayBar(snapshot: snapshot, now: now)
                addCard(snapshot)
                list(snapshot)
                if !snapshot.journal.isEmpty { journal(snapshot.journal) }
            }
        }
        .onReceive(ticker) { now = $0 }
        .task(id: Key(day: day, refresh: repo.refreshSeq, hydration: repo.hydrationSeq, caffeine: caffeine.intakes.count)) {
            await load()
        }
        .sheet(item: $editor) { target in
            TimelineEntrySheet(target: target) { await load() }
        }
    }

    private struct Key: Equatable {
        let day: Date, refresh: Int, hydration: Int, caffeine: Int
    }

    private func load() async {
        let next = await repo.timeline(day: day)
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion || snapshot?.day != next?.day ? nil : StrandMotion.interactive) { snapshot = next }
    }

    // MARK: - Day

    private var dayHeader: some View {
        HStack {
            step("chevron.left", label: "Previous day", by: 1)
            Spacer(minLength: 0)
            Button { pickingDay = true } label: {
                VStack(spacing: 0) {
                    Text(dayTitle).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .opacity(abs(dayOffset) <= 1 ? 1 : 0)
                        .frame(height: abs(dayOffset) <= 1 ? nil : 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Choose a day"))
            .popover(isPresented: $pickingDay) {
                DatePicker("Choose a day", selection: Binding(get: { day }, set: { pick($0) }),
                           in: ...(Calendar.current.date(byAdding: .day, value: 30, to: now) ?? now),
                           displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding()
                    .frame(minWidth: 320)
                    .modifier(PopoverOnPhone())
            }
            Spacer(minLength: 0)
            step("chevron.right", label: "Next day", by: -1).disabled(dayOffset <= -30)
        }
    }

    private var dayTitle: String {
        switch dayOffset {
        case -1: return String(localized: "Tomorrow")
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        default: return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    private func step(_ symbol: String, label: LocalizedStringKey, by days: Int) -> some View {
        Button {
            StrandHaptic.selection.play()
            dayOffset += days
            added = []
        } label: {
            Image(systemName: symbol)
                .font(StrandFont.glyph(15, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: 44, height: 44)
                .background(StrandPalette.surfaceRaised, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func pick(_ date: Date) {
        let calendar = Calendar.current
        dayOffset = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        added = []
        pickingDay = false
    }

    // MARK: - Adding

    private var parsed: TimelineDraft? {
        TimelineEntryParser.parse(typed, day: day, now: now, uses24Hour: AppClock.uses24Hour).map(TimelineDraft.init)
    }

    private func addCard(_ snapshot: TimelineSnapshot) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    TextField(text: $typed, prompt: Text("Coffee at 8 or sauna 19:00–19:30")
                        .foregroundColor(StrandPalette.textTertiary)) { Text("Add to timeline") }
                        .textFieldStyle(.plain)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit(addTyped)
                    Button {
                        if parsed == nil { editor = .new(at: defaultStart(snapshot)) } else { addTyped() }
                    } label: {
                        Image(systemName: parsed == nil ? "plus" : "arrow.up")
                            .font(StrandFont.glyph(16, weight: .bold))
                            .foregroundStyle(StrandPalette.onAccent)
                            .frame(width: 36, height: 36)
                            .background(StrandPalette.accent, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(parsed == nil ? Text("Choose an entry") : Text("Add"))
                }
                if let parsed {
                    HStack(spacing: 10) {
                        TimelineGlyph(symbol: parsed.kind.symbol, tint: parsed.kind.tint, size: 30, planned: parsed.start > now)
                        Text(verbatim: parsed.title).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                        Text(verbatim: [parsed.dayText(shown: day), parsed.timeText, parsed.amount].compactMap { $0 }.joined(separator: " · "))
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                } else if !added.isEmpty {
                    undoRow
                } else {
                    chips(snapshot.quickAdds)
                }
            }
        }
    }

    private func chips(_ items: [TimelineQuickAdd]) -> some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.self) { item in
                let draft = TimelineDraft(kind: item.kind, name: item.name)
                Button {
                    var draft = draft
                    draft.start = Calendar.current.isDateInToday(day) ? now : defaultStart(snapshot)
                    // A chip on another day needs a time first.
                    if Calendar.current.isDateInToday(day) { add(draft) } else { editor = .draft(draft) }
                } label: {
                    VStack(spacing: 6) {
                        TimelineGlyph(symbol: item.kind.symbol, tint: item.kind.tint, size: 44)
                        Text(verbatim: draft.title).font(StrandFont.caption).foregroundStyle(StrandPalette.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(LiquidPressStyle())
                .accessibilityLabel(Text("Add \(draft.title)"))
            }
        }
    }

    private var undoRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(ScoreRamp.recovery.tip)
            Text("\(added[0].title) added").font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
            Spacer(minLength: 8)
            Button("Undo") {
                let items = added
                added = []
                Task {
                    for item in items { await repo.removeTimeline(item) }
                    await load()
                }
            }
            .font(StrandFont.subhead.weight(.semibold))
            .foregroundStyle(StrandPalette.accent)
            .buttonStyle(.plain)
            .frame(minHeight: 44)
        }
        .task(id: added.map(\.id)) {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { withAnimation { added = [] } }
        }
    }

    private func addTyped() {
        guard let parsed else { return }
        typed = ""
        typing = false
        if parsed.start > now {
            Task { await repo.saveTimelinePlan(parsed.plan()); await show(parsed.start) }
        } else {
            add(parsed)
        }
    }

    private func add(_ draft: TimelineDraft) {
        StrandHaptic.commit.play()
        Task {
            let refs = await repo.logTimeline(draft)
            await show(draft.start)
            withAnimation(StrandMotion.interactive) { added = snapshot?.items.filter { refs.contains($0.id) } ?? [] }
        }
    }

    /// Follows an entry to its day, so "sauna yesterday at 18" is seen where it went.
    private func show(_ date: Date) async {
        if !Calendar.current.isDate(date, inSameDayAs: day) { pick(date) }
        await load()
    }

    private func defaultStart(_ snapshot: TimelineSnapshot?) -> Date {
        if Calendar.current.isDateInToday(day) { return now }
        return Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    // MARK: - The list

    private enum Row: Identifiable {
        case item(TimelineItem), gap(DateInterval)
        var id: String {
            switch self {
            case .item(let item): item.id
            case .gap(let gap): "gap:\(gap.start.timeIntervalSince1970)"
            }
        }
        var isGap: Bool { if case .gap = self { true } else { false } }
        var time: Date {
            switch self {
            case .item(let item): item.start
            case .gap(let gap): gap.start
            }
        }
    }

    private func rows(_ snapshot: TimelineSnapshot) -> [Row] {
        let calendar = Calendar.current
        let isToday = calendar.isDateInToday(day)
        // The empty hours that matter are the waking ones.
        let morning = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? day
        let woke = snapshot.asleep.last { $0.end < day.addingTimeInterval(14 * 3600) }?.end ?? morning
        let evening = snapshot.asleep.last { $0.start > day.addingTimeInterval(18 * 3600) }?.start
            ?? day.addingTimeInterval(22 * 3600)
        let busy = snapshot.items.map { $0.start...max($0.start, $0.end ?? $0.start) }
        let gaps = TimelineDay.gaps(busy, from: woke, until: isToday ? min(now, evening) : evening)
        return (snapshot.items.map(Row.item) + gaps.map(Row.gap)).sorted { $0.time < $1.time }
    }

    @ViewBuilder private func list(_ snapshot: TimelineSnapshot) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 0) {
                let rows = rows(snapshot)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack(spacing: 12) {
                        Text(verbatim: row.isGap ? "" : clock(row.time))
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .frame(width: 46, alignment: .trailing)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        content(row)
                    }
                    .frame(minHeight: 54)
                    .background(alignment: .leading) {
                        // The line the day hangs on, from the first row's middle to the last one's.
                        GeometryReader { geo in
                            let first = index == 0, last = index == rows.count - 1
                            Rectangle().fill(StrandPalette.hairline)
                                .frame(width: 2, height: max(0, geo.size.height * (first && last ? 0 : first || last ? 0.5 : 1)))
                                .offset(x: 46 + 12 + 18, y: first ? geo.size.height / 2 : 0)
                        }
                    }
                }
                if rows.isEmpty {
                    Text("Nothing here yet. Type or tap to add the first entry.")
                        .font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private func content(_ row: Row) -> some View {
        switch row {
        case .item(let item): itemRow(item)
        case .gap(let gap):
            Button { editor = .new(at: gap.start.roundedUp(minutes: 30)) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(StrandFont.glyph(11, weight: .bold))
                        .foregroundStyle(StrandPalette.textSecondary)
                        .frame(width: 24, height: 24)
                        .background { Circle().fill(StrandPalette.surfaceRaised); Circle().fill(StrandPalette.surfaceInset) }
                        .frame(width: 38)
                    Text("Add")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Add an entry at \(clock(gap.start.roundedUp(minutes: 30)))"))
        }
    }

    private func itemRow(_ item: TimelineItem) -> some View {
        let tint = item.kind?.tint ?? (item.source == .sleep ? StrandPalette.metricPurple : ScoreRamp.effort.tip)
        return HStack(spacing: 12) {
            Button { if item.isEditable { editor = .item(item) } } label: {
                HStack(spacing: 12) {
                    TimelineGlyph(symbol: item.symbol, tint: tint, planned: item.isPlan)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: item.title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                        if item.isPlan {
                            Text("Planned").font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                        } else if let end = item.end {
                            Text("Until \(clock(end))").font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    if let detail = item.detail {
                        Text(verbatim: detail).font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(item.isEditable)
            .accessibilityHint(item.isEditable ? Text("Edit") : Text(verbatim: ""))
            if item.isPlan {
                Button {
                    StrandHaptic.success.play()
                    Task { await repo.completeTimelinePlan(item); await load() }
                } label: {
                    Image(systemName: "circle")
                        .font(StrandFont.glyph(24))
                        .foregroundStyle(StrandPalette.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -10)
                .accessibilityLabel(Text("Mark \(item.title) as done"))
            }
        }
    }

    private func clock(_ date: Date) -> String { AppClock.hourMinuteFormatter().string(from: date) }

    // MARK: - Journal

    private func journal(_ answers: [String]) -> some View {
        Button(action: openJournal) {
            NoopCard {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(icon: "book").foregroundStyle(StrandPalette.restColor).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Journal").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                        Text(verbatim: answers.joined(separator: " · "))
                            .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(StrandFont.glyph(12, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Keeps the calendar a popover on iPhone, where it would otherwise become a full sheet.
private struct PopoverOnPhone: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.presentationCompactAdaptation(.popover)
        #else
        content
        #endif
    }
}

extension Date {
    func roundedUp(minutes: Int) -> Date {
        let step = Double(minutes) * 60
        return Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / step).rounded(.up) * step)
    }
}

private extension TimelineDraft {
    /// The day, only when it is not the one on screen.
    func dayText(shown: Date) -> String? {
        Calendar.current.isDate(start, inSameDayAs: shown) ? nil : start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

// MARK: - The day bar

/// 24 hours as a strip of sky. Sleep is the violet part, workouts and entries are marks, and what has not
/// happened yet stays pale.
private struct DayBar: View {
    let snapshot: TimelineSnapshot
    let now: Date

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    legend(ScoreRamp.rest.tip, "Asleep", snapshot.asleepMinutes.map { TimelineKind.duration($0 * 60) } ?? "–")
                    Spacer(minLength: 8)
                    if let awake { legend(ScoreRamp.effort.colors[1], "Awake", TimelineKind.duration(awake)) }
                }
                GeometryReader { geo in
                    let width = geo.size.width
                    ZStack(alignment: .topLeading) {
                        LinearGradient(stops: StrandPalette.daySky, startPoint: .leading, endPoint: .trailing)
                            .overlay(AtmosphericGrainOverlay(opacity: 0.12, fadesBottom: false))
                            .frame(height: 34)
                            .overlay(alignment: .leading) {
                                ForEach(snapshot.asleep, id: \.start) { span in
                                    segment(span, width: width)
                                        .overlay(alignment: .center) {
                                            Image(systemName: "moon.fill").font(StrandFont.glyph(11, weight: .bold))
                                                .foregroundStyle(StrandPalette.onDark)
                                                .opacity(x(span.end, width) - x(span.start, width) > 26 ? 1 : 0)
                                                .offset(x: (x(span.start, width) + x(span.end, width)) / 2 - width / 2)
                                        }
                                }
                            }
                            .overlay(alignment: .trailing) {
                                // What is still to come.
                                Rectangle().fill(StrandPalette.surfaceRaised.opacity(0.72))
                                    .frame(width: max(0, width - x(now, width)))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        ForEach(snapshot.items.filter { $0.source != .sleep }) { item in
                            Capsule().fill(item.kind?.tint ?? ScoreRamp.effort.tip)
                                .opacity(item.isPlan ? 0.4 : 1)
                                .frame(width: max(6, item.end.map { x($0, width) - x(item.start, width) } ?? 6), height: 6)
                                .offset(x: min(width - 6, x(item.start, width)), y: 40)
                        }
                        if snapshot.day.contains(now) {
                            Capsule().fill(StrandPalette.textPrimary)
                                .frame(width: 3, height: 44)
                                .offset(x: x(now, width) - 1.5, y: -5)
                        }
                    }
                }
                .frame(height: 46)
                HStack {
                    ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                        Text(verbatim: hourLabel(hour))
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                        if hour < 24 { Spacer(minLength: 0) }
                    }
                }
                .padding(.top, -4)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func segment(_ span: DateInterval, width: CGFloat) -> some View {
        LinearGradient(colors: [ScoreRamp.rest.tip, ScoreRamp.rest.colors[1]], startPoint: .bottom, endPoint: .top)
            .frame(width: max(2, x(span.end, width) - x(span.start, width)))
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(x: x(span.start, width))
    }

    private func x(_ date: Date, _ width: CGFloat) -> CGFloat {
        width * min(1, max(0, date.timeIntervalSince(snapshot.day.start) / snapshot.day.duration))
    }

    /// Time awake so far, once a night is known. Without one it would only be the clock.
    private var awake: Double? {
        guard !snapshot.asleep.isEmpty, now > snapshot.day.start else { return nil }
        let until = min(now, snapshot.day.end)
        let asleep = snapshot.asleep.reduce(0) { $0 + max(0, min($1.end, until).timeIntervalSince($1.start)) }
        return until.timeIntervalSince(snapshot.day.start) - asleep
    }

    private func legend(_ tint: Color, _ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(label).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            Text(verbatim: value).font(StrandFont.captionNumber.weight(.semibold)).foregroundStyle(StrandPalette.textPrimary)
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        guard !AppClock.uses24Hour else { return String(hour) }
        return ["12a", "6a", "12p", "6p", "12a"][hour / 6]
    }
}
