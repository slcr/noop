import SwiftUI
import StrandDesign
import WidgetKit

// The sleep, steps and vitals widgets. They only draw what the app published in `WidgetSnapshot`, and a
// missing reading shows as missing.

private func duration(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
}

/// The ring with its headline and one line under it, the way the app's score pages open.
private struct RingReadout: View {
    let percent: Double?
    let ramp: ScoreRamp
    let headline: String
    let caption: String?

    var body: some View {
        VStack(spacing: 0) {
            WidgetRing(value: percent.map { "\(Int(($0 * 100).rounded()))" } ?? "—", fraction: percent, ramp: ramp)
                .padding(.bottom, 4)
            Text(headline)
                .font(StrandFont.rounded(20, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
            if let caption {
                Text(caption)
                    .font(StrandFont.rounded(11, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary.opacity(0.85))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sleep

struct SleepWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var sleep: SleepGlance? { entry.snapshot.currentSleep(now: entry.date) }

    private func readout(_ sleep: SleepGlance?) -> some View {
        RingReadout(percent: sleep.map { Double($0.asleepMin) / Double(max(1, $0.needMin)) }, ramp: .rest,
                    headline: sleep.map { duration($0.asleepMin) } ?? String(localized: "Sleep"),
                    caption: sleep.map(balance) ?? String(localized: "No sleep tracked last night"))
    }

    private func balance(_ sleep: SleepGlance) -> String {
        let minutes = sleep.balanceMin
        if minutes == 0 { return String(localized: "Sleep need met") }
        return minutes < 0 ? String(localized: "\(duration(-minutes)) short of need")
                           : String(localized: "\(duration(minutes)) over need")
    }

    /// "Last night" only while that is true. The night before is named by its weekday.
    private func title(_ sleep: SleepGlance) -> String {
        sleep.day == WidgetSnapshot.localDayNumber(entry.date)
            ? String(localized: "Last night") : sleep.wake.formatted(.dateTime.weekday(.wide))
    }

    private func stageTotal(_ stage: SleepStage, _ minutes: Int) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 4) {
                Circle().fill(StrandPalette.sleepStageColor(stage, palette: .noop)).frame(width: 7, height: 7)
                Text(stage.label)
            }
            Text(duration(minutes)).foregroundStyle(StrandPalette.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(stage.label), \(duration(minutes))"))
    }

    private func nightPanel(_ sleep: SleepGlance) -> some View {
        VStack(spacing: 8) {
            Text(title(sleep))
                .font(StrandFont.rounded(13, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if sleep.segments.isEmpty {
                Spacer(minLength: 0)
            } else {
                Hypnogram(intervals: sleep.segments.compactMap { segment in
                    SleepStage(rawValue: segment.stage).map {
                        SleepInterval(stage: $0, start: TimeInterval(segment.start), end: TimeInterval(segment.end))
                    }
                }, height: family == .systemLarge ? 50 : 66, showsStageAxis: false, showsHover: false, smoothingSeconds: 0)
            }
            HStack {
                Label { Text(sleep.bed, format: .dateTime.hour().minute()) } icon: { Image(systemName: "moon.zzz.fill") }
                Spacer(minLength: 4)
                Label { Text(sleep.wake, format: .dateTime.hour().minute()) } icon: { Image(systemName: "sun.max.fill") }
            }
            .labelStyle(.titleAndIcon)
            if family == .systemLarge {
                HStack(spacing: 0) {
                    stageTotal(.deep, sleep.deepMin)
                    stageTotal(.rem, sleep.remMin)
                    stageTotal(.light, sleep.lightMin)
                }
            }
        }
        .font(StrandFont.rounded(11, weight: .semibold))
        .foregroundStyle(StrandPalette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(10)
        .frame(maxHeight: .infinity)
        .widgetPanel()
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                if let sleep {
                    HStack(spacing: 12) {
                        readout(sleep).frame(width: 112)
                        nightPanel(sleep)
                    }
                } else {
                    readout(nil)
                }
            case .systemLarge:
                VStack(spacing: 12) {
                    if let sleep {
                        HStack(spacing: 12) {
                            readout(sleep).frame(width: 118)
                            nightPanel(sleep)
                        }
                        .frame(height: 166)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Last 7 nights")
                                .font(StrandFont.rounded(13, weight: .bold))
                                .foregroundStyle(StrandPalette.textPrimary)
                            WeekRails(values: DayValue.week(sleep.nights, endingOn: sleep.day), target: sleep.needMin,
                                      ramp: .rest, endingOn: sleep.wake)
                        }
                        .padding(12)
                        .frame(maxHeight: .infinity)
                        .widgetPanel()
                    } else {
                        readout(nil)
                    }
                }
            default:
                readout(sleep)
            }
        }
        .widgetCanvas { WidgetScene(name: "widgetLake") }
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SleepWidget", provider: NOOPProvider()) { SleepWidgetView(entry: $0) }
            .configurationDisplayName("Sleep")
            .description("How long you slept against your need, with stages and the last seven nights.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

// MARK: - Steps

private extension StepsGlance? {
    func week(_ date: Date) -> [Int?] {
        DayValue.week(self?.counts ?? [], endingOn: WidgetSnapshot.localDayNumber(date))
    }
    func target(_ date: Date) -> Int? { self?.goal ?? DayValue.averageBeforeToday(week(date)) }
}

private let stepsRamp = ScoreRamp.age(.younger)

/// The last seven days against the goal, or against the average of the earlier days without one.
struct StepsWeekPanel: View {
    let steps: StepsGlance?
    let date: Date

    private var trailing: Text? {
        guard steps.week(date)[6] != nil else { return nil }
        switch steps?.source {
        case .strap?: return Text("Strap")
        case .phone?: return Text("Apple Health")
        case .estimate?: return Text("Estimate")
        case nil: return nil
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Steps").foregroundStyle(StrandPalette.textPrimary)
                Spacer(minLength: 4)
                trailing?
                    .font(StrandFont.rounded(11, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            .font(StrandFont.rounded(13, weight: .bold))
            WeekRails(values: steps.week(date), target: steps.target(date) ?? 1, ramp: stepsRamp, endingOn: date)
        }
        .padding(10)
        .widgetPanel()
    }
}

struct StepsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var steps: StepsGlance? { entry.snapshot.steps }

    private var readout: some View {
        let today = steps.week(entry.date)[6], target = steps.target(entry.date)
        let caption: String?
        if let today {
            if let goal = steps?.goal {
                caption = today >= goal ? String(localized: "Goal reached")
                                        : String(localized: "\((goal - today).formatted()) to go")
            } else {
                caption = target.map { String(localized: "Average \($0.formatted())") }
            }
        } else {
            caption = String(localized: "No steps yet today")
        }
        let share = today.flatMap { today in target.map { Double(today) / Double(max(1, $0)) } }
        return RingReadout(percent: share, ramp: stepsRamp,
                           headline: today?.formatted() ?? String(localized: "Steps"), caption: caption)
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 12) {
                    readout.frame(width: 112)
                    StepsWeekPanel(steps: steps, date: entry.date)
                }
            } else {
                readout
            }
        }
        .widgetCanvas { WidgetScene(name: "widgetMeadow") }
    }
}

struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StepsWidget", provider: NOOPProvider()) { StepsWidgetView(entry: $0) }
            .configurationDisplayName("Steps")
            .description("Today's steps, how far to your goal, and the last seven days.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

// MARK: - Vitals

struct VitalsWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode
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
        let outside = VitalRangeSummary.counts(items).outside
        VStack(alignment: .leading, spacing: large ? 14 : 8) {
            HStack(spacing: 6) {
                if !items.isEmpty {
                    Image(systemName: outside == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(outside == 0 ? NoopVisualStyle.mint : NoopVisualStyle.iconOrange)
                }
                Text(VitalRangeSummary.headline(items) ?? String(localized: "Vital Signs"))
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer(minLength: 8)
                if let vitals, vitals.day != WidgetSnapshot.localDayNumber(entry.date) {
                    Text("Yesterday")
                        .font(StrandFont.rounded(11, weight: .medium))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
            .font(StrandFont.rounded(large ? 22 : 15, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if items.isEmpty {
                Text("No vital signs available yet")
                    .font(StrandFont.rounded(13, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
                Spacer(minLength: 0)
            } else {
                GeometryReader { geo in
                    VitalRails(items, railHeight: max(40, geo.size.height - (large ? 72 : 38)), large: large,
                               flat: mode != .fullColor)
                }
            }
        }
        .padding(large ? 6 : 2)
        .widgetCanvas { WidgetSky(date: entry.date) }
    }
}

struct VitalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VitalsWidget", provider: NOOPProvider()) { VitalsWidgetView(entry: $0) }
            .configurationDisplayName("Vital Signs")
            .description("Your recovery vitals, each on your own usual range.")
            .supportedFamilies([.systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
