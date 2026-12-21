import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

/// Adds or changes one entry. Turning on "Plan ahead" makes it a plan with a repeat and a reminder.
struct TimelineEntrySheet: View {
    enum Target: Identifiable {
        case new(at: Date), draft(TimelineDraft), item(TimelineItem)
        var id: String {
            switch self {
            case .new: "new"
            case .draft: "draft"
            case .item(let item): item.id
            }
        }
    }

    let target: Target
    let onChanged: () async -> Void

    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TimelineDraft
    @State private var name: String
    @State private var planned: Bool
    @State private var mask: Int
    @State private var remind: Bool
    @State private var remindersOff = false
    @State private var saving = false

    init(target: Target, onChanged: @escaping () async -> Void) {
        self.target = target
        self.onChanged = onChanged
        let draft: TimelineDraft
        var plan: TimelinePlanRow?
        switch target {
        case .new(let date): draft = TimelineDraft(kind: .water, start: date)
        case .draft(let given): draft = given
        case .item(let item):
            draft = item.draft ?? TimelineDraft(kind: .other, start: item.start)
            if case .plan(let row) = item.source { plan = row }
        }
        _draft = State(initialValue: draft)
        _name = State(initialValue: draft.name ?? "")
        _planned = State(initialValue: plan != nil || draft.start > Date())
        _mask = State(initialValue: plan?.weekdayMask ?? 0)
        _remind = State(initialValue: plan?.remind ?? false)
    }

    private var item: TimelineItem? { if case .item(let item) = target { item } else { nil } }

    var body: some View {
        ScreenScaffold(title: item == nil ? "Add entry" : "Edit entry", isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if item == nil {
                    kinds
                } else {
                    HStack(spacing: 14) {
                        TimelineGlyph(symbol: draft.kind.symbol, tint: draft.kind.tint, size: 48)
                        Text(verbatim: draft.kind.title).font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
                NoopCard {
                    VStack(spacing: 14) {
                        if draft.kind.takesName {
                            TextField(text: $name, prompt: Text(namePrompt).foregroundColor(StrandPalette.textTertiary)) { Text("Name") }
                                .textFieldStyle(.plain)
                                .font(StrandFont.body)
                                .foregroundStyle(StrandPalette.textPrimary)
                                .frame(minHeight: 32)
                            Divider().overlay(StrandPalette.hairline)
                        }
                        DatePicker("Time", selection: startBinding, displayedComponents: [.date, .hourAndMinute])
                        Divider().overlay(StrandPalette.hairline)
                        amountRow
                    }
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                }
                NoopCard { planSection }
                NoopButton(planned ? "Save plan" : item == nil ? "Add" : "Save", fullWidth: true) { save() }
                    .disabled(saving || (draft.kind == .other && trimmedName == nil))
                if let item {
                    Button { finish { await repo.removeTimeline(item) } } label: {
                        Text(item.isPlan ? "Delete plan" : "Delete entry")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.statusCritical)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 480, height: 680)
        #endif
        .background(StrandPalette.surfaceBase)
    }

    private var trimmedName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var namePrompt: LocalizedStringKey {
        switch draft.kind {
        case .meal: "Lunch"
        case .supplement: "Magnesium"
        case .alcohol: "Glass of wine"
        default: "Name"
        }
    }

    // MARK: - Kind

    private var kinds: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
            ForEach(TimelineKind.allCases, id: \.self) { kind in
                let on = kind == draft.kind
                Button { choose(kind) } label: {
                    VStack(spacing: 6) {
                        TimelineGlyph(symbol: kind.symbol, tint: kind.tint, size: 48)
                            .overlay(Circle().strokeBorder(kind.tint, lineWidth: on ? 2.5 : 0))
                        Text(verbatim: kind.title).font(StrandFont.caption.weight(on ? .semibold : .regular))
                            .foregroundStyle(on ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func choose(_ kind: TimelineKind) {
        guard kind != draft.kind else { return }
        StrandHaptic.selection.play()
        draft.kind = kind
        draft.count = 1
        draft.millilitres = nil
        draft.milligrams = nil
        draft.end = kind.usualMinutes.map { draft.start.addingTimeInterval(Double($0) * 60) }
        name = ""
    }

    // MARK: - Time and amount

    private var startBinding: Binding<Date> {
        Binding(get: { draft.start }, set: { new in
            let length = draft.end?.timeIntervalSince(draft.start)
            draft.start = new
            draft.end = length.map { new.addingTimeInterval($0) }
            planned = planned || new > Date()
        })
    }

    @ViewBuilder private var amountRow: some View {
        if draft.kind == .water {
            let ml = Int(draft.millilitres ?? Double(waterSize))
            Stepper(value: Binding(get: { ml }, set: { draft.millilitres = Double($0) }), in: 50...3000, step: 50) {
                labelled("Amount", TimelineKind.volume(Double(ml)))
            }
        } else if let usual = draft.kind.usualMinutes {
            let minutes = Int((draft.end ?? draft.start).timeIntervalSince(draft.start) / 60)
            Stepper(value: Binding(get: { minutes }, set: { draft.end = $0 > 0 ? draft.start.addingTimeInterval(Double($0) * 60) : nil }),
                    in: 0...720, step: usual < 10 ? 1 : 5) {
                labelled("Duration", minutes > 0 ? TimelineKind.duration(Double(minutes) * 60) : "–")
            }
        } else {
            Stepper(value: $draft.count, in: 1...10) { labelled("Amount", "\(draft.count) ×") }
        }
    }

    private func labelled(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 8)
            Text(verbatim: value).font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textSecondary)
        }
        .padding(.trailing, 8)
    }

    private var waterSize: Int {
        UserDefaults.standard.object(forKey: HydrationStore.customSizeKey) as? Int ?? HydrationGoal.cupML
    }

    // MARK: - Plan

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $planned.animation(StrandMotion.interactive)) {
                Label { Text("Plan ahead") } icon: { Image(systemName: "calendar.badge.clock").foregroundStyle(StrandPalette.metricPurple) }
            }
            .disabled(item?.isPlan == true)
            if planned {
                Divider().overlay(StrandPalette.hairline)
                Text("Repeat on").font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                WeekdayPicker(mask: $mask)
                Divider().overlay(StrandPalette.hairline)
                Toggle(isOn: Binding(get: { remind }, set: setRemind)) {
                    Label { Text("Remind me") } icon: { Image(systemName: "bell.fill").foregroundStyle(ScoreRamp.effort.tip) }
                }
                if remindersOff {
                    Text("Notifications are off for NOOP. Turn them on in Settings to get reminders.")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.statusWarning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(StrandFont.body)
        .foregroundStyle(StrandPalette.textPrimary)
        .toggleStyle(.switch)
        .tint(StrandPalette.accent)
    }

    private func setRemind(_ on: Bool) {
        remind = on
        remindersOff = false
        guard on else { return }
        Task {
            if await !TimelineReminders.authorize() {
                remind = false
                remindersOff = true
            }
        }
    }

    // MARK: - Saving

    private func save() {
        var result = draft
        if draft.kind.takesName { result.name = trimmedName }
        if result.kind == .water, result.millilitres == nil { result.millilitres = Double(waterSize) }
        let item = item
        finish {
            if planned {
                var plan = result.plan(mask: mask, remind: remind)
                if case .plan(let old) = item?.source { plan.id = old.id } else if let item { await repo.removeTimeline(item) }
                await repo.saveTimelinePlan(plan)
            } else if let item {
                await repo.replaceTimeline(item, with: result)
            } else {
                await repo.logTimeline(result)
            }
        }
    }

    private func finish(_ work: @escaping () async -> Void) {
        saving = true
        Task {
            await work()
            await onChanged()
            StrandHaptic.commit.play()
            dismiss()
        }
    }
}

extension TimelineDraft {
    func plan(mask: Int = 0, remind: Bool = false) -> TimelinePlanRow {
        let clock = Calendar.current.dateComponents([.hour, .minute], from: start)
        return TimelinePlanRow(kind: kind.rawValue, name: name, count: count, milligrams: milligrams,
                               millilitres: millilitres, minute: (clock.hour ?? 0) * 60 + (clock.minute ?? 0),
                               durationMin: end.map { Int($0.timeIntervalSince(start) / 60) },
                               weekdayMask: mask, day: Repository.localDayKey(start), remind: remind)
    }
}
