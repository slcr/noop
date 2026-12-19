#if canImport(AlarmKit)
import WidgetKit
import SwiftUI
import ActivityKit
import AlarmKit

/// The snooze countdown of the iPhone wake alarm (`PhoneWakeAlarm`), on the Lock Screen and in the
/// Dynamic Island.
///
/// AlarmKit draws the ringing alarm itself, but a countdown (the snooze) is shown through the app's own
/// Live Activity for `AlarmAttributes` of the app's metadata type. Without this, a snoozed alarm would
/// count down with nothing on screen. Every word comes from the attributes, localized app-side.
@available(iOS 26.0, *)
struct WakeAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WakeAlarmMetadata>.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "alarm.fill")
                    .font(.title2)
                    .foregroundStyle(context.attributes.tintColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(context.attributes, context.state))
                        .font(.caption).foregroundStyle(.secondary)
                    remaining(context.state)
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                }
                Spacer()
            }
            .padding()
            .activityBackgroundTint(.clear)
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label { Text(title(context.attributes, context.state)) } icon: {
                        Image(systemName: "alarm.fill").foregroundStyle(context.attributes.tintColor)
                    }
                    .font(.subheadline)
                    .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    remaining(context.state)
                        .font(.system(.subheadline, design: .rounded).monospacedDigit())
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(context.attributes.tintColor)
            } compactTrailing: {
                remaining(context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(context.attributes.tintColor)
            }
        }
    }
}

@available(iOS 26.0, *)
private func title(_ attributes: AlarmAttributes<WakeAlarmMetadata>,
                   _ state: AlarmPresentationState) -> LocalizedStringResource {
    if case .alert = state.mode { return attributes.presentation.alert.title }
    return attributes.presentation.countdown?.title ?? attributes.presentation.alert.title
}

/// Counts down to the end of the snooze on its own; a paused or ringing alarm shows a static glyph.
@available(iOS 26.0, *)
@ViewBuilder
private func remaining(_ state: AlarmPresentationState) -> some View {
    switch state.mode {
    case .countdown(let countdown):
        Text(timerInterval: Date.now...max(Date.now, countdown.fireDate), countsDown: true)
    case .paused:
        Image(systemName: "pause.fill")
    default:
        Image(systemName: "bell.and.waves.left.and.right.fill")
    }
}
#endif
