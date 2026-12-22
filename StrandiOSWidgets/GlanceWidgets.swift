import SwiftUI
import StrandDesign
import WidgetKit

// The sleep, steps and vitals widgets. They only draw what the app published in `WidgetSnapshot`, and a
// missing reading shows as missing.

func duration(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
}

/// The ring around the metric's symbol, its number, and one quiet line under it.
struct RingReadout: View {
    let symbol: String
    let fraction: Double?
    let ramp: ScoreRamp
    let headline: String
    let caption: String?

    var body: some View {
        VStack(spacing: 0) {
            WidgetRing(value: "", fraction: fraction, ramp: ramp, symbol: symbol)
                .padding(.bottom, 6)
            Text(headline)
                .font(StrandFont.rounded(20, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
            if let caption {
                Text(caption)
                    .font(StrandFont.rounded(11, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The night as a stepped chart from awake at the top down to deep, each stage in the Sleep page's colour.
private struct NightSteps: View {
    let segments: [SleepGlance.Segment]

    private static let order: [SleepStage] = [.awake, .rem, .light, .deep]

    var body: some View {
        Canvas { context, size in
            guard let end = segments.map(\.end).max(), end > 0 else { return }
            let bar: CGFloat = 8
            var joints = Path()
            var bars: [(Path, Color)] = []
            var last: (end: Int, y: CGFloat)?
            for segment in segments.sorted(by: { $0.start < $1.start }) {
                guard let stage = SleepStage(rawValue: segment.stage), let level = Self.order.firstIndex(of: stage) else { continue }
                let x0 = size.width * CGFloat(segment.start) / CGFloat(end)
                let x1 = size.width * CGFloat(segment.end) / CGFloat(end)
                let y = bar / 2 + (size.height - bar) * CGFloat(level) / CGFloat(Self.order.count - 1)
                // A stretch without a stage stays a gap; nothing was measured there.
                if let last, last.end == segment.start {
                    joints.move(to: CGPoint(x: x0, y: last.y))
                    joints.addLine(to: CGPoint(x: x0, y: y))
                }
                let rect = CGRect(x: x0, y: y - bar / 2, width: max(2, x1 - x0), height: bar)
                bars.append((Path(roundedRect: rect, cornerRadius: min(bar, rect.width) / 2), StrandPalette.sleepStageColor(stage)))
                last = (segment.end, y)
            }
            context.stroke(joints, with: .color(StrandPalette.textPrimary.opacity(0.22)), lineWidth: 1.5)
            for (path, color) in bars { context.fill(path, with: .color(color)) }
        }
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}

// MARK: - Sleep

struct SleepWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var sleep: SleepGlance? { entry.snapshot.currentSleep(now: entry.date) }

    private func readout(_ sleep: SleepGlance?) -> some View {
        RingReadout(symbol: "moon.fill", fraction: sleep.map { Double($0.asleepMin) / Double(max(1, $0.needMin)) }, ramp: .rest,
                    headline: sleep.map { duration($0.asleepMin) } ?? String(localized: "Sleep"),
                    caption: sleep.map(balance) ?? String(localized: "No sleep tracked last night"))
    }

    private func balance(_ sleep: SleepGlance) -> String {
        let minutes = sleep.balanceMin
        if minutes == 0 { return String(localized: "Sleep need met") }
        return minutes < 0 ? String(localized: "\(duration(-minutes)) short of need")
                           : String(localized: "\(duration(minutes)) over need")
    }

    /// How long each stage lasted. The dots double as the chart's legend.
    private func stageTotals(_ sleep: SleepGlance, awake: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            stageTotal(.deep, sleep.deepMin)
            stageTotal(.rem, sleep.remMin)
            stageTotal(.light, sleep.lightMin)
            if awake { stageTotal(.awake, sleep.awakeMin) }
        }
        .font(StrandFont.rounded(11, weight: .medium))
        .foregroundStyle(StrandPalette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func stageTotal(_ stage: SleepStage, _ minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Circle().fill(StrandPalette.sleepStageColor(stage)).frame(width: 6, height: 6).widgetAccentable()
                Text(stage.label)
            }
            Text(duration(minutes))
                .font(StrandFont.rounded(12, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func night(_ sleep: SleepGlance) -> some View {
        VStack(spacing: 8) {
            // The night before last is named, so it cannot pass for last night.
            if sleep.day != WidgetSnapshot.localDayNumber(entry.date) {
                Text(sleep.wake, format: .dateTime.weekday(.wide))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if sleep.segments.isEmpty {
                Spacer(minLength: 0)
            } else {
                NightSteps(segments: sleep.segments)
            }
            HStack {
                Text(sleep.bed, format: .dateTime.hour().minute())
                Spacer(minLength: 4)
                Text(sleep.wake, format: .dateTime.hour().minute())
            }
        }
        .font(StrandFont.rounded(11, weight: .medium))
        .foregroundStyle(StrandPalette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxHeight: .infinity)
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                if let sleep {
                    HStack(spacing: 20) {
                        readout(sleep).frame(width: 112)
                        VStack(spacing: 8) {
                            night(sleep)
                            stageTotals(sleep, awake: false)
                        }
                    }
                } else {
                    readout(nil)
                }
            case .systemLarge:
                if let sleep {
                    let week = DayValue.week(sleep.nights, endingOn: sleep.day)
                    let slept = week.compactMap { $0 }
                    VStack(spacing: 16) {
                        HStack(spacing: 20) {
                            readout(sleep).frame(width: 118)
                            night(sleep).padding(.vertical, 6)
                        }
                        .frame(height: 142)
                        stageTotals(sleep, awake: true)
                        VStack(spacing: 8) {
                            WeekCaption(average: slept.isEmpty ? nil : duration(slept.reduce(0, +) / slept.count),
                                        target: duration(sleep.needMin))
                            WeekRails(values: week, target: sleep.needMin, ramp: .rest, endingOn: sleep.wake)
                        }
                    }
                } else {
                    readout(nil)
                }
            default:
                readout(sleep)
            }
        }
        .widgetCanvas { WidgetSurface(ramp: .rest) }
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

extension StepsGlance? {
    func week(_ date: Date) -> [Int?] {
        DayValue.week(self?.counts ?? [], endingOn: WidgetSnapshot.localDayNumber(date))
    }
    func target(_ date: Date) -> Int? { self?.goal ?? DayValue.averageBeforeToday(week(date)) }
}

private let stepsRamp = ScoreRamp.age(.younger)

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
        return RingReadout(symbol: "figure.walk", fraction: share, ramp: stepsRamp,
                           headline: today?.formatted() ?? String(localized: "Steps"), caption: caption)
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 20) {
                    readout.frame(width: 112)
                    // Measured against the goal, or the average of the earlier days without one.
                    let week = steps.week(entry.date)
                    VStack(spacing: 8) {
                        WeekCaption(average: DayValue.averageBeforeToday(week)?.formatted(), target: steps?.goal?.formatted())
                        WeekRails(values: week, target: steps.target(entry.date), ramp: stepsRamp, endingOn: entry.date)
                    }
                }
            } else {
                readout
            }
        }
        .widgetCanvas { WidgetSurface(ramp: stepsRamp) }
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
                                  number: reading.number, unit: reading.unit, value: reading.value, range: range,
                                  note: reading.note)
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
        .widgetCanvas { WidgetSurface(ramp: items.isEmpty ? nil : outside == 0 ? .age(.younger) : .effort) }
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
