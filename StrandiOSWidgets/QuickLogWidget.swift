import AppIntents
import SwiftUI
import WidgetKit
import StrandDesign

extension QuickLogDestination: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Log type"
    static var caseDisplayRepresentations: [QuickLogDestination: DisplayRepresentation] = [
        .hydration: "Hydration", .caffeine: "Caffeine", .journal: "Journal", .workout: "Workouts"
    ]
}

struct QuickLogConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Quick Log"
    static var description = IntentDescription("Open NOOP to log water, caffeine, a workout, or your journal.")

    @Parameter(title: "Log type", default: .hydration)
    var destination: QuickLogDestination
}

struct QuickLogEntry: TimelineEntry {
    let date: Date
    let destination: QuickLogDestination
}

struct QuickLogProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuickLogEntry {
        QuickLogEntry(date: Date(), destination: .hydration)
    }

    func snapshot(for configuration: QuickLogConfiguration, in context: Context) async -> QuickLogEntry {
        QuickLogEntry(date: Date(), destination: configuration.destination)
    }

    func timeline(for configuration: QuickLogConfiguration, in context: Context) async -> Timeline<QuickLogEntry> {
        let entry = QuickLogEntry(date: Date(), destination: configuration.destination)
        // These are navigation shortcuts, so no periodic refresh or shared health-data snapshot is needed.
        return Timeline(entries: [entry], policy: .never)
    }
}

struct QuickLogWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: QuickLogEntry

    private func tint(for destination: QuickLogDestination) -> Color {
        switch destination {
        case .hydration: return NoopVisualStyle.iconCyan
        case .caffeine:  return NoopVisualStyle.iconOrange
        case .journal:   return NoopVisualStyle.iconViolet
        case .workout:   return ScoreRamp.effort.tip
        }
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                medium
            case .accessoryCircular:
                Image(systemName: entry.destination.symbol)
                    .font(StrandFont.title2)
                    .accessibilityLabel(Text(entry.destination.title))
            case .accessoryRectangular:
                Label(entry.destination.title, systemImage: entry.destination.symbol)
                    .font(StrandFont.headline)
            default:
                VStack(spacing: 8) {
                    WidgetDisc(symbol: entry.destination.symbol, tint: tint(for: entry.destination), diameter: 78)
                        .overlay(alignment: .bottomTrailing) {
                            // Its two colours would merge into a blob on a tinted Home Screen.
                            if mode == .fullColor {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, tint(for: entry.destination))
                                    .accessibilityHidden(true)
                            }
                        }
                    Text(entry.destination.title)
                        .font(StrandFont.rounded(17, weight: .bold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .widgetURL(entry.destination.url)
        .containerBackground(for: .widget) { WidgetSky(date: entry.date) }
    }

    private var medium: some View {
        HStack(spacing: 8) {
            ForEach(QuickLogDestination.allCases) { destination in
                Link(destination: destination.url) {
                    VStack(spacing: 10) {
                        WidgetDisc(symbol: destination.symbol, tint: tint(for: destination), diameter: 54)
                        Text(destination.title)
                            .font(StrandFont.rounded(13, weight: .semibold))
                            .foregroundStyle(StrandPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .widgetPanel()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(destination.title))
            }
        }
        .padding(12)
    }
}

/// Opens the existing app editors, keeping storage, consent, validation, and edit/delete in one place.
struct QuickLogWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NOOPQuickLog", intent: QuickLogConfiguration.self,
                               provider: QuickLogProvider()) { entry in
            QuickLogWidgetView(entry: entry)
        }
        .configurationDisplayName("Quick Log")
        .description("Open NOOP to log water, caffeine, a workout, or your journal.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

#Preview(as: .systemSmall) { QuickLogWidget() } timeline: {
    QuickLogEntry(date: Date(), destination: .hydration)
}

#Preview(as: .systemMedium) { QuickLogWidget() } timeline: {
    QuickLogEntry(date: Date(), destination: .hydration)
}
