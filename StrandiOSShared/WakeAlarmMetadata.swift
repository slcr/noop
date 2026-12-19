#if os(iOS) && canImport(AlarmKit)
import AlarmKit

/// Metadata for the iPhone wake alarm NOOP schedules through AlarmKit (`PhoneWakeAlarm`).
///
/// Shared between the app (which schedules the alarm) and the widget extension (which draws the snooze
/// countdown as a Live Activity): AlarmKit matches the two by this exact type. It carries nothing, since
/// the alarm's title, buttons and tint already travel in `AlarmAttributes`.
@available(iOS 26.0, *)
public struct WakeAlarmMetadata: AlarmMetadata {
    public init() {}
}
#endif
