import SwiftUI
import StrandDesign
import WidgetKit

// The sleep, steps and vitals widgets. They only draw what the app published in `WidgetSnapshot`, and a
// missing reading shows as missing.

// MARK: - Shared pieces

private struct GlanceTitle: View {
    let text: LocalizedStringKey
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).foregroundStyle(StrandPalette.textSecondary)
        }
        .font(StrandFont.rounded(13, weight: .semibold))
        .lineLimit(1)
    }
}

/// Seven days as bars, today last. A day without a reading keeps its empty slot.
private struct WeekBars: View {
    let values: [Int?]
    let tint: Color
    var goal: Int?
    let endingOn: Date

    private var top: Double { Double(max(values.compactMap { $0 }.max() ?? 0, goal ?? 0, 1)) }

    private func letter(_ index: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: index - 6, to: endingOn) ?? endingOn
        return calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(values.indices, id: \.self) { index in
                        let value = values[index]
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(value == nil ? StrandPalette.textPrimary.opacity(0.08)
                                  : tint.opacity(index == 6 ? 1 : 0.4))
                            .frame(maxWidth: .infinity)
                            .frame(height: value.map { max(3, geo.size.height * Double($0) / top) } ?? 3)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .overlay(alignment: .top) {
                    if let goal {
                        Path { path in
                            path.move(to: .zero)
                            path.addLine(to: CGPoint(x: geo.size.width, y: 0))
                        }
                        .stroke(StrandPalette.textSecondary.opacity(0.7),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(height: 1)
                        .offset(y: geo.size.height * (1 - Double(goal) / top))
                    }
                }
            }
            HStack(spacing: 5) {
                ForEach(values.indices, id: \.self) { index in
                    Text(verbatim: letter(index))
                        .font(StrandFont.rounded(9, weight: index == 6 ? .bold : .medium))
                        .foregroundStyle(index == 6 ? StrandPalette.textPrimary : StrandPalette.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    func glanceBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(StrandPalette.surfaceBase, for: .widget)
    }
}

private func duration(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
}

// MARK: - Sleep

struct SleepWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var tint: Color { ScoreRamp.rest.tip }
    private var sleep: SleepGlance? { entry.snapshot.currentSleep(now: entry.date) }

    /// "Last night" only while that is true. The night before is named by its weekday.
    private func title(_ sleep: SleepGlance) -> LocalizedStringKey {
        sleep.day == WidgetSnapshot.localDayNumber(entry.date)
            ? "Last night" : "\(sleep.wake.formatted(.dateTime.weekday(.wide)))"
    }

    private func balance(_ sleep: SleepGlance) -> String {
        let minutes = sleep.balanceMin
        if minutes == 0 { return String(localized: "Sleep need met") }
        return minutes < 0 ? String(localized: "\(duration(-minutes)) short of need")
                           : String(localized: "\(duration(minutes)) over need")
    }

    private func readout(_ sleep: SleepGlance) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GlanceTitle(text: title(sleep), symbol: "moon.fill", tint: tint)
            Text(duration(sleep.asleepMin))
                .font(StrandFont.rounded(28, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(balance(sleep))
                .font(StrandFont.rounded(13, weight: .semibold))
                .foregroundStyle(sleep.balanceMin < 0 ? StrandPalette.statusWarning : StrandPalette.statusPositive)
                .lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Label { Text(sleep.bed, format: .dateTime.hour().minute()) } icon: { Image(systemName: "bed.double.fill") }
                Label { Text(sleep.wake, format: .dateTime.hour().minute()) } icon: { Image(systemName: "sun.max.fill") }
            }
            .font(StrandFont.rounded(12, weight: .medium))
            .foregroundStyle(StrandPalette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func stageTotal(_ stage: SleepStage, _ minutes: Int) -> some View {
        HStack(spacing: 3) {
            Circle().fill(StrandPalette.sleepStageColor(stage, palette: .noop)).frame(width: 6, height: 6)
            Text(duration(minutes))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(stage.label), \(duration(minutes))"))
    }

    private func detail(_ sleep: SleepGlance) -> some View {
        VStack(spacing: 8) {
            if !sleep.segments.isEmpty {
                Hypnogram(intervals: sleep.segments.compactMap { segment in
                    SleepStage(rawValue: segment.stage).map {
                        SleepInterval(stage: $0, start: TimeInterval(segment.start), end: TimeInterval(segment.end))
                    }
                }, height: 56, showsStageAxis: false, showsHover: false, smoothingSeconds: 0)
            }
            HStack(spacing: 4) {
                stageTotal(.deep, sleep.deepMin)
                stageTotal(.rem, sleep.remMin)
                stageTotal(.light, sleep.lightMin)
            }
            .font(StrandFont.rounded(10, weight: .semibold))
            .foregroundStyle(StrandPalette.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.7)
            WeekBars(values: DayValue.week(sleep.nights, endingOn: sleep.day), tint: tint,
                     goal: sleep.needMin, endingOn: sleep.wake)
        }
    }

    var body: some View {
        Group {
            if let sleep {
                if family == .systemMedium {
                    HStack(spacing: 16) {
                        readout(sleep).frame(maxWidth: 118, alignment: .leading)
                        detail(sleep)
                    }
                } else {
                    readout(sleep)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    GlanceTitle(text: "Sleep", symbol: "moon.fill", tint: tint)
                    Text(verbatim: "—").font(StrandFont.rounded(28, weight: .bold))
                        .foregroundStyle(StrandPalette.textTertiary)
                    Text("No sleep tracked last night")
                        .font(StrandFont.rounded(13, weight: .medium))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
        .glanceBackground()
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SleepWidget", provider: NOOPProvider()) { SleepWidgetView(entry: $0) }
            .configurationDisplayName("Sleep")
            .description("How long you slept against your need, with stages and the last seven nights.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Steps

struct StepsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var tint: Color { NoopVisualStyle.iconCyan }
    private var steps: StepsGlance? { entry.snapshot.steps }
    private var week: [Int?] {
        DayValue.week(steps?.counts ?? [], endingOn: WidgetSnapshot.localDayNumber(entry.date))
    }

    private var status: String? {
        guard let today = week[6] else { return String(localized: "No steps yet today") }
        guard let goal = steps?.goal else { return nil }
        return today >= goal ? String(localized: "Goal reached") : String(localized: "\((goal - today).formatted()) to go")
    }

    private var source: LocalizedStringKey? {
        guard week[6] != nil else { return nil }
        switch steps?.source {
        case .strap?: return "Strap"
        case .phone?: return "Apple Health"
        case .estimate?: return "Estimate"
        case nil: return nil
        }
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            GlanceTitle(text: "Steps", symbol: "figure.walk", tint: tint)
            Text(week[6]?.formatted() ?? "—")
                .font(StrandFont.rounded(28, weight: .bold))
                .foregroundStyle(week[6] == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let status {
                Text(status)
                    .font(StrandFont.rounded(13, weight: .semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var bars: some View {
        WeekBars(values: week, tint: tint, goal: steps?.goal, endingOn: entry.date)
    }

    @ViewBuilder private var sourceLabel: some View {
        if let source {
            Text(source)
                .font(StrandFont.rounded(11, weight: .medium))
                .foregroundStyle(StrandPalette.textTertiary)
        }
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        readout
                        Spacer(minLength: 0)
                        sourceLabel
                    }
                    .frame(maxWidth: 118, alignment: .leading)
                    bars
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    readout
                    bars
                }
            }
        }
        .glanceBackground()
    }
}

struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StepsWidget", provider: NOOPProvider()) { StepsWidgetView(entry: $0) }
            .configurationDisplayName("Steps")
            .description("Today's steps, how far to your goal, and the last seven days.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Vitals

struct VitalsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var vitals: VitalsGlance? { entry.snapshot.currentVitals(now: entry.date) }

    private var items: [VitalRangeItem] {
        (vitals?.readings ?? []).map { reading in
            var range: ClosedRange<Double>?
            if let lower = reading.lower, let upper = reading.upper, lower <= upper { range = lower...upper }
            return VitalRangeItem(id: reading.key, title: reading.title, symbol: reading.symbol,
                                  number: reading.number, unit: reading.unit, value: reading.value, range: range)
        }
    }

    var body: some View {
        let items = items
        let large = family == .systemLarge
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(items.isEmpty ? String(localized: "Vital Signs")
                     : VitalRangeSummary.headline(items) ?? String(localized: "Vital Signs"))
                    .font(StrandFont.rounded(large ? 20 : 14, weight: .bold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                if let vitals, vitals.day != WidgetSnapshot.localDayNumber(entry.date) {
                    Text("Yesterday")
                        .font(StrandFont.rounded(11, weight: .medium))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
            if items.isEmpty {
                Text("No vital signs available yet")
                    .font(StrandFont.rounded(13, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .padding(.top, 4)
            } else {
                ForEach(items) { item in
                    Spacer(minLength: 0)
                    VitalRangeRow(item)
                }
                if large { Spacer(minLength: 0) }
            }
        }
        .glanceBackground()
    }
}

struct VitalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VitalsWidget", provider: NOOPProvider()) { VitalsWidgetView(entry: $0) }
            .configurationDisplayName("Vital Signs")
            .description("Your recovery vitals, each on your own usual range.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
