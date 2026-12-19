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
                let accent = tint(for: entry.destination)
                VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                    Label("Quick Log", systemImage: "plus.circle.fill")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer(minLength: 0)
                    Image(systemName: entry.destination.symbol)
                        .font(StrandFont.glyph(22, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 44, height: 44)
                        .background(accent.opacity(0.14), in: Circle())
                    Text(entry.destination.title)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .widgetURL(entry.destination.url)
        .containerBackground(for: .widget) { StrandPalette.surfaceBase }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Label("Quick Log", systemImage: "plus.circle.fill")
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textSecondary)
            HStack(spacing: NoopMetrics.space2) {
                ForEach(QuickLogDestination.allCases) { destination in
                    let accent = tint(for: destination)
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    Link(destination: destination.url) {
                        VStack(spacing: 6) {
                            Image(systemName: destination.symbol)
                                .font(StrandFont.glyph(17, weight: .semibold))
                                .foregroundStyle(accent)
                                .frame(width: 34, height: 34)
                                .background(accent.opacity(0.14), in: Circle())
                            Text(destination.title)
                                .font(StrandFont.caption.weight(.medium))
                                .foregroundStyle(StrandPalette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(NoopVisualStyle.surface, in: shape)
                        .overlay(shape.strokeBorder(NoopVisualStyle.liftHairline,
                                                    lineWidth: NoopVisualStyle.liftHairlineWidth))
                        .contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(destination.title))
                }
            }
        }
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
    }
}

#Preview(as: .systemSmall) { QuickLogWidget() } timeline: {
    QuickLogEntry(date: Date(), destination: .hydration)
}

#Preview(as: .systemMedium) { QuickLogWidget() } timeline: {
    QuickLogEntry(date: Date(), destination: .hydration)
}
