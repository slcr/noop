import SwiftUI
import StrandDesign

/// Native journal logging, yes/no chips and numeric fields for the merged behaviour catalog plus a
/// custom-question field, hosted at the top of Insights. Answers write under
/// `Repository.journalDeviceId` ("noop-journal"), NEVER the imported source, so a CSV re-import can't
/// clobber them and clearing is safe (imported rows are never touched). Tri-state: tapping the selected
/// chip again clears the answer. Day attribution follows the importer's wake-day convention, answers
/// describe the night and day leading into the selected morning, so logged days line up with imported
/// history.
///
/// v2 (#322): items sit under collapsible groups (Nutrition / Supplements / …); an item can be a
/// numeric value (with a unit) instead of a toggle; and custom items can be renamed / regrouped /
/// converted / reordered in edit mode. The stored KEY (`canonical`) never changes on a rename, so all
/// history, logged and imported, stays joined under the original question.
struct JournalLogCard: View {
    @EnvironmentObject var repo: Repository
    /// The journal catalog is single-user state owned here (UserDefaults-backed), so hosting the card
    /// needs no app-level injection.
    @StateObject private var catalog = JournalCatalogStore()

    /// Distinct imported question strings (from InsightsView's load), adopted into the catalog so
    /// logged answers and imported history group under the same behaviour.
    let importedQuestions: [String]
    /// question → answeredYes for the selected day, native rows only (drives the chip state).
    let answers: [String: Bool]
    /// question → numeric value for the selected day, native rows only (drives the numeric fields).
    let numericAnswers: [String: Double]
    @Binding var dayOffset: Int            // -1 = tomorrow, 0 = today, 1 = yesterday
    /// False when the host already titles the screen "Journal" (the iOS journal sheet), so the card
    /// doesn't repeat it.
    let showsHeader: Bool
    let onChanged: () -> Void              // parent re-runs load() after a write

    init(importedQuestions: [String], answers: [String: Bool],
         numericAnswers: [String: Double] = [:], dayOffset: Binding<Int>,
         showsHeader: Bool = true,
         onChanged: @escaping () -> Void) {
        self.importedQuestions = importedQuestions
        self.answers = answers
        self.numericAnswers = numericAnswers
        self._dayOffset = dayOffset
        self.showsHeader = showsHeader
        self.onChanged = onChanged
    }

    @State private var customDraft = ""
    @State private var customIsNumeric = false
    @State private var customGroup: JournalGroup = .other
    /// Edit mode: swaps the answer controls for rename/group/convert/remove, reveals hidden items and
    /// the add-item form.
    @State private var editing = false
    /// Collapsed groups (persisted per group).
    @AppStorage("journal.collapsedGroups") private var collapsedGroupsRaw = ""
    /// The item being renamed (drives the rename sheet).
    @State private var renaming: JournalCatalogItem?
    @State private var renameDraft = ""
    /// Days in the picker range that carry at least one native answer (the strip's dots).
    @State private var loggedDays: Set<String> = []

    private func date(for offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
    }

    private var dayKey: String { Repository.localDayKey(date(for: dayOffset)) }

    /// The resolved, grouped catalog for the current imported set. Hidden items included only while
    /// editing (so they can be restored in place).
    private var resolved: [JournalCatalogItem] {
        catalog.resolvedItems(imported: importedQuestions, includeHidden: editing)
    }

    /// Items grouped by their group, each group ordered by sortIndex then display.
    private func items(in group: JournalGroup) -> [JournalCatalogItem] {
        resolved.filter { $0.group == group }
            .sorted { ($0.sortIndex, $0.display) < ($1.sortIndex, $1.display) }
    }

    private func isAnswered(_ item: JournalCatalogItem) -> Bool {
        item.kind.isNumeric ? numericAnswers[item.canonical] != nil : answers[item.canonical] != nil
    }

    private var collapsedGroups: Set<String> {
        Set(collapsedGroupsRaw.split(separator: ",").map(String.init))
    }

    private func toggleCollapsed(_ group: JournalGroup) {
        var set = collapsedGroups
        if set.contains(group.rawValue) { set.remove(group.rawValue) } else { set.insert(group.rawValue) }
        collapsedGroupsRaw = set.sorted().joined(separator: ",")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            if showsHeader {
                SectionHeader("Journal", overline: "Log")
            }
            if !editing { dayStrip }
            NoopCard(tint: StrandPalette.restColor) {
                VStack(alignment: .leading, spacing: 14) {
                    summaryRow

                    ForEach(JournalGroup.displayOrder, id: \.self) { group in
                        groupBlock(group)
                    }

                    if editing {
                        Divider().overlay(StrandPalette.hairline)
                        addForm
                    } else {
                        Text(dayOffset == -1
                             ? "Logging ahead: today's habits show up in tomorrow morning's recovery."
                             : "Answers cover the night and day leading into this morning, like a WHOOP export.")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .sheet(item: $renaming) { item in renameSheet(item) }
        .task(id: LoggedDaysKey(answers: answers, numeric: numericAnswers, dayKey: dayKey)) {
            await loadLoggedDays()
        }
    }

    private struct LoggedDaysKey: Equatable {
        let answers: [String: Bool]
        let numeric: [String: Double]
        let dayKey: String
    }

    private func loadLoggedDays() async {
        guard let oldest = Self.journalDayOffsets.max(), let newest = Self.journalDayOffsets.min() else { return }
        loggedDays = await repo.nativeJournalDays(from: Repository.localDayKey(date(for: oldest)),
                                                  to: Repository.localDayKey(date(for: newest)))
    }

    // MARK: - Summary row

    /// The selected day in words plus progress, with the edit toggle on the trailing edge (kept inside
    /// the card so it never sits under a sheet's floating Done button).
    private var summaryRow: some View {
        let visible = resolved.filter { !$0.hidden }
        let answered = visible.filter(isAnswered).count
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    Text("Edit list")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("Renaming keeps the original question, so WHOOP imports still line up.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(date(for: dayOffset).formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("\(answered) of \(visible.count) answered")
                        .font(StrandFont.caption)
                        .foregroundStyle(answered == visible.count && answered > 0
                                         ? StrandPalette.restColor : StrandPalette.textTertiary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() }
            } label: {
                Text(editing ? "Done" : "Edit list")
                    .font(StrandFont.footnote.weight(.semibold))
                    .foregroundStyle(StrandPalette.restColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(StrandPalette.restColor.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Day strip

    /// Day picker (#656): Tomorrow back through the last 7 days as a compact week strip (weekday +
    /// date), chronological left→right, with a dot under each day that already has answers. Fits the
    /// width, so no horizontal scrolling and no clipped "x days ago" pills.
    private var dayStrip: some View {
        HStack(spacing: 4) {
            ForEach(Self.journalDayOffsets, id: \.self) { off in
                dayCell(off)
            }
        }
    }

    private func dayCell(_ offset: Int) -> some View {
        let d = date(for: offset)
        let selected = dayOffset == offset
        let logged = loggedDays.contains(Repository.localDayKey(d))
        return Button {
            dayOffset = offset
            onChanged()   // reload the selected day's answers
        } label: {
            VStack(spacing: 3) {
                Text(d.formatted(.dateTime.weekday(.abbreviated)))
                    .font(StrandFont.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(selected ? StrandPalette.surfaceBase.opacity(0.85) : StrandPalette.textTertiary)
                Text(d.formatted(.dateTime.day()))
                    .font(StrandFont.number(17))
                    .foregroundStyle(selected ? StrandPalette.surfaceBase
                                     : offset == 0 ? StrandPalette.restColor : StrandPalette.textPrimary)
                Circle()
                    .fill(selected ? StrandPalette.surfaceBase : StrandPalette.restColor)
                    .frame(width: 4, height: 4)
                    .opacity(logged ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(selected ? StrandPalette.restColor : StrandPalette.surfaceInset,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(offset == 0 && !selected ? StrandPalette.restColor.opacity(0.5) : StrandPalette.hairline,
                        lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(journalDayLabel(offset)))
        .accessibilityValue(Text(d.formatted(date: .complete, time: .omitted)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Group block

    @ViewBuilder private func groupBlock(_ group: JournalGroup) -> some View {
        let groupItems = items(in: group)
        // Empty groups hidden outside edit mode; in edit mode all six show so items can be moved in.
        if !groupItems.isEmpty || editing {
            let collapsed = collapsedGroups.contains(group.rawValue)
            let answered = groupItems.filter { !$0.hidden && isAnswered($0) }.count
            let total = groupItems.filter { !$0.hidden }.count
            VStack(alignment: .leading, spacing: 10) {
                Button { withAnimation(.easeInOut(duration: 0.2)) { toggleCollapsed(group) } } label: {
                    HStack(spacing: 6) {
                        Text(group.title.uppercased())
                            .font(StrandFont.overline)
                            .tracking(StrandFont.overlineTracking)
                            .foregroundStyle(StrandPalette.textTertiary)
                        Spacer()
                        if !editing, total > 0 {
                            Text(verbatim: "\(answered)/\(total)")
                                .font(StrandFont.caption)
                                .monospacedDigit()
                                .foregroundStyle(answered == total ? StrandPalette.restColor : StrandPalette.textTertiary)
                        }
                        Image(systemName: "chevron.down")
                            .font(StrandFont.glyph(10, weight: .semibold))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .rotationEffect(.degrees(collapsed ? -90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(group.title), \(answered) of \(total) answered, \(collapsed ? String(localized: "collapsed") : String(localized: "expanded"))")

                if !collapsed {
                    ForEach(groupItems) { item in itemRow(item) }
                }
            }
        }
    }

    // MARK: - Item row

    @ViewBuilder private func itemRow(_ item: JournalCatalogItem) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: item.display)   // rename ?? starter label ?? canonical; data, not a UI literal
                .font(StrandFont.body)
                .foregroundStyle(item.hidden ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                .strikethrough(item.hidden, color: StrandPalette.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if editing {
                editControls(item)
            } else if item.kind.isNumeric {
                numericField(item)
            } else {
                yesNoControl(item)
            }
        }
        .frame(minHeight: 36)
    }

    // MARK: - Yes / No

    /// One joined two-segment control per question. Tri-state: re-tapping the filled segment clears the
    /// answer (natural-key delete scoped to "noop-journal", imported rows can never be removed this way).
    private func yesNoControl(_ item: JournalCatalogItem) -> some View {
        let current = answers[item.canonical]
        return HStack(spacing: 0) {
            answerSegment("Yes", q: item.canonical, value: true, current: current,
                          fill: StrandPalette.restColor)
            answerSegment("No", q: item.canonical, value: false, current: current,
                          fill: StrandPalette.textSecondary)
        }
        .padding(2)
        .background(StrandPalette.surfaceInset, in: Capsule())
        .overlay(Capsule().stroke(StrandPalette.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: item.display))
    }

    private func answerSegment(_ label: LocalizedStringKey, q: String, value: Bool, current: Bool?,
                               fill: Color) -> some View {
        let selected = current == value
        return Button {
            Task {
                if selected {
                    await repo.clearJournalAnswer(day: dayKey, question: q)
                } else {
                    await repo.saveJournalAnswer(day: dayKey, question: q, answeredYes: value)
                }
                onChanged()
            }
        } label: {
            Text(label)
                .font(StrandFont.footnote.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(selected ? StrandPalette.surfaceBase : StrandPalette.textSecondary)
                .frame(minWidth: 44)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(selected ? fill : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.easeOut(duration: 0.15), value: selected)
    }

    // MARK: - Numeric field

    private func numericField(_ item: JournalCatalogItem) -> some View {
        let current = numericAnswers[item.canonical]
        return HStack(spacing: 6) {
            stepperButton("minus", q: item.canonical, current: current)
            NumericLogField(
                value: current,
                placeholder: "—",
                onCommit: { v in commitNumeric(item.canonical, value: v) })
            .frame(width: 64)
            if let unit = item.kind.unitLabel, !unit.isEmpty {
                Text(verbatim: unit)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            stepperButton("plus", q: item.canonical, current: current)
            if current != nil {
                Button {
                    Task { await repo.clearJournalAnswer(day: dayKey, question: item.canonical); onChanged() }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(item.display)")
            }
        }
    }

    private func stepperButton(_ symbol: String, q: String, current: Double?) -> some View {
        Button {
            let base = current ?? 0
            let next = max(0, symbol == "plus" ? base + 1 : base - 1)
            commitNumeric(q, value: next)
        } label: {
            Image(icon: "\(symbol).circle")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "plus" ? "Increase" : "Decrease")
    }

    private func commitNumeric(_ q: String, value: Double) {
        Task {
            await repo.saveJournalNumeric(day: dayKey, question: q, value: value)
            onChanged()
        }
    }

    // MARK: - Edit-mode controls

    private func editControls(_ item: JournalCatalogItem) -> some View {
        HStack(spacing: 10) {
            if item.hidden {
                Button { catalog.restore(item.canonical) } label: {
                    Text("Restore")
                        .font(StrandFont.footnote.weight(.semibold))
                        .foregroundStyle(StrandPalette.restColor)
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    Button("Rename…") { startRename(item) }
                    Menu("Group") {
                        ForEach(JournalGroup.displayOrder, id: \.self) { g in
                            Button(g.title) { catalog.setGroup(item.canonical, to: g) }
                        }
                    }
                    if item.kind.isNumeric {
                        Button("Change to Yes/No") { catalog.setKind(item.canonical, to: .bool) }
                    } else {
                        Button("Change to Number") { catalog.setKind(item.canonical, to: .numeric(unitLabel: nil)) }
                    }
                } label: {
                    Image(icon: "slider.horizontal.3")
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Edit \(item.display)")

                removeButton(item)
            }
        }
    }

    /// Edit-mode control: delete a custom question / hide a built-in one. Tinted red to read as removal.
    private func removeButton(_ item: JournalCatalogItem) -> some View {
        Button { catalog.remove(item.canonical) } label: {
            Image(systemName: "minus.circle.fill")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.statusCritical)
        }
        .buttonStyle(.plain)
        .help(item.custom ? "Delete this custom item" : "Hide this item")
        .accessibilityLabel(item.custom ? "Delete \(item.display)" : "Hide \(item.display)")
    }

    // MARK: - Rename sheet

    private func startRename(_ item: JournalCatalogItem) {
        renameDraft = item.display
        renaming = item
    }

    private func renameSheet(_ item: JournalCatalogItem) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            Text("Rename item").font(StrandFont.headline)
            TextField("Display name", text: $renameDraft)
                .textFieldStyle(.roundedBorder)
            Text("History stays under the original question so WHOOP imports still line up.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NoopMetrics.space3) {
                Button("Cancel") { renaming = nil }
                    .buttonStyle(NoopButtonStyle(.secondary, fullWidth: true))
                Button("Save") {
                    catalog.rename(item.canonical, to: renameDraft)
                    renaming = nil
                }
                .buttonStyle(NoopButtonStyle(.primary, fullWidth: true))
            }
        }
        .padding(NoopMetrics.space4)
        .frame(minWidth: 320)
        #if os(iOS)
        .presentationDetents([.height(240)])
        #endif
    }

    // MARK: - Add form (edit mode only)

    private var trimmedDraft: String { customDraft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ADD ITEM")
                .font(StrandFont.overline)
                .tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textTertiary)
            TextField("e.g. Late workout", text: $customDraft)
                .font(StrandFont.body)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(StrandPalette.hairline, lineWidth: 1))
                .onSubmit(addCustom)
            HStack(spacing: 10) {
                Picker("Type", selection: $customIsNumeric) {
                    Text("Yes/No").tag(false)
                    Text("Number").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Menu {
                    Picker("Group", selection: $customGroup) {
                        ForEach(JournalGroup.displayOrder, id: \.self) { g in
                            Text(g.title).tag(g)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: customGroup.title)
                        Image(systemName: "chevron.up.chevron.down").font(StrandFont.glyph(9, weight: .semibold))
                    }
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("New item group")
                Spacer(minLength: 0)
                Button(action: addCustom) {
                    Text("Add")
                        .font(StrandFont.footnote.weight(.semibold))
                        .foregroundStyle(trimmedDraft.isEmpty ? StrandPalette.textTertiary : StrandPalette.surfaceBase)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(trimmedDraft.isEmpty ? StrandPalette.surfaceInset : StrandPalette.restColor,
                                    in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(trimmedDraft.isEmpty)
            }
        }
    }

    private func addCustom() {
        let t = trimmedDraft
        guard !t.isEmpty else { return }
        catalog.addCustom(t, kind: customIsNumeric ? .numeric(unitLabel: nil) : .bool, group: customGroup)
        customDraft = ""
    }

    // MARK: - Day range

    /// The bounded day-picker range (#656): Tomorrow (-1) plus today and the 6 prior days, chronological
    /// oldest → newest left-to-right. Bounded on purpose — journal answers feed the correlation engine, so
    /// unbounded backfill of stale days would distort it (matches WHOOP's limited retroactive window).
    private static let journalDayOffsets: [Int] = Array((-1...6).reversed())

    /// Spoken label for a day-picker offset (daysBack; -1 = Tomorrow). "%lld days ago" is a String
    /// Catalog key, so 2–6 stay localized just like the twin "%lld nights ago" (#527/#656).
    private func journalDayLabel(_ offset: Int) -> LocalizedStringKey {
        switch offset {
        case -1: return "Tomorrow"
        case 0: return "Today"
        case 1: return "Yesterday"
        default: return "\(offset) days ago"
        }
    }
}

/// A compact numeric log field: shows the current value or a ghost placeholder, commits a Double on
/// return / focus-out. Kept small so the numeric row reads like the yes/no pills.
private struct NumericLogField: View {
    let value: Double?
    let placeholder: String
    let onCommit: (Double) -> Void

    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.center)
            .font(StrandFont.number(15))
            .onAppear { text = value.map(Self.format) ?? "" }
            .onChangeCompat(of: value) { v in text = v.map(Self.format) ?? "" }
            .onSubmit { commit() }
        #if os(iOS)
            .keyboardType(.decimalPad)
        #endif
    }

    private func commit() {
        let cleaned = text.replacingOccurrences(of: ",", with: ".")
        if let v = Double(cleaned) { onCommit(v) }
    }

    private static func format(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
