import Foundation
import SwiftUI
import StrandDesign
#if os(iOS) && canImport(AlarmKit)
import AlarmKit
#endif

/// The iPhone's own loud wake alarm, scheduled through Apple's AlarmKit (iOS 26 and later).
///
/// An AlarmKit alarm is a system alarm: it rings like the Clock app's, through silent mode and Focus,
/// full-screen on the Lock Screen and in the Dynamic Island, with Stop and Snooze. It is the loud wake a
/// sideloaded build could not offer before, because a local notification needs the critical-alert
/// entitlement to break through silent mode.
///
/// It rings at the SAME schedule the strap alarm buzzes at: the base wake time, the per-day overrides and
/// the strap alarm's weekdays. One schedule, so the screen never shows two answers to "what wakes me".
///
/// The alarms live in the system, not in this process, so they ring with NOOP closed. `sync` replaces them
/// only when the wanted schedule differs from what is already scheduled, so calling it on every foreground
/// never cancels an alarm that is ringing or snoozed.
///
/// Everywhere AlarmKit is missing (macOS, iOS 17 to 25) `isSupported` is false and every call is a no-op.
enum PhoneWakeAlarm {
    /// Whether the user switched the iPhone alarm on. Written only once the alarm is actually scheduled.
    static let enabledKey = "alarm.phoneRingEnabled"
    /// Snooze length, the Clock app's.
    static let snoozeMinutes = 9

    enum Outcome { case scheduled, denied, failed }

    /// One alarm to schedule: a wake minute and the Calendar weekdays (1 = Sun … 7 = Sat) it rings on.
    struct RingTime: Equatable {
        let minute: Int
        let weekdays: [Int]
    }

    static var isSupported: Bool {
        #if os(iOS) && canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    static var isEnabled: Bool { isSupported && UserDefaults.standard.bool(forKey: enabledKey) }

    /// The alarms a schedule needs: one per distinct wake minute, each repeating weekly on its days.
    ///
    /// Same rules as `AppModel.nextSmartAlarmDate`, which arms the strap: an empty weekday set means every
    /// day, out-of-range days are dropped, and a valid per-day override replaces the base time on its day.
    /// A non-empty set that filters to nothing rings on no day at all. Pure, so it is unit-testable.
    nonisolated static func ringTimes(minutes: Int, weekdays: Set<Int>, overrides: [Int: Int]) -> [RingTime] {
        let valid = weekdays.filter { (1...7).contains($0) }
        if !weekdays.isEmpty && valid.isEmpty { return [] }
        let days = weekdays.isEmpty ? Set(1...7) : valid
        let cleanOverrides = overrides.filter { (1...7).contains($0.key) && (0..<24 * 60).contains($0.value) }
        let grouped = Dictionary(grouping: days) { cleanOverrides[$0] ?? minutes }
        return grouped
            .filter { (0..<24 * 60).contains($0.key) }
            .map { RingTime(minute: $0.key, weekdays: $0.value.sorted()) }
            .sorted { $0.minute < $1.minute }
    }

    /// Switches the alarm on: asks for permission the first time, schedules, and only then stores the switch.
    @MainActor
    static func enable(minutes: Int, weekdays: Set<Int>, overrides: [Int: Int]) async -> Outcome {
        #if os(iOS) && canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let manager = AlarmManager.shared
            var state = manager.authorizationState
            if state == .notDetermined {
                state = (try? await manager.requestAuthorization()) ?? .denied
            }
            guard state == .authorized else { return .denied }
            do {
                try await replace(with: ringTimes(minutes: minutes, weekdays: weekdays, overrides: overrides))
                UserDefaults.standard.set(true, forKey: enabledKey)
                return .scheduled
            } catch {
                return .failed
            }
        }
        #endif
        return .failed
    }

    /// Switches the alarm off and cancels every alarm NOOP scheduled.
    @MainActor
    static func disable() async {
        UserDefaults.standard.set(false, forKey: enabledKey)
        #if os(iOS) && canImport(AlarmKit)
        if #available(iOS 26.0, *) { try? await replace(with: []) }
        #endif
    }

    /// Brings the scheduled alarms in line with the schedule: the wanted set while the switch is on, none
    /// while it is off. Leaves the system alone when it already matches.
    @MainActor
    static func sync(minutes: Int, weekdays: Set<Int>, overrides: [Int: Int]) async {
        #if os(iOS) && canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let wanted = isEnabled ? ringTimes(minutes: minutes, weekdays: weekdays, overrides: overrides) : []
            try? await replace(with: wanted)
        }
        #endif
    }

    #if os(iOS) && canImport(AlarmKit)
    /// Cancels NOOP's alarms and schedules `ringTimes` in their place, unless the scheduled set already
    /// equals it. `AlarmManager.alarms` only lists this app's alarms, and NOOP schedules no other kind.
    @available(iOS 26.0, *)
    @MainActor
    private static func replace(with ringTimes: [RingTime]) async throws {
        let manager = AlarmManager.shared
        let wanted = ringTimes.map(schedule(for:))
        let existing = (try? manager.alarms) ?? []
        if Set(existing.compactMap(\.schedule)) == Set(wanted) && existing.count == wanted.count { return }
        for alarm in existing { try? manager.cancel(id: alarm.id) }
        guard !wanted.isEmpty, manager.authorizationState == .authorized else { return }
        let attributes = Self.attributes()
        for schedule in wanted {
            let configuration = AlarmManager.AlarmConfiguration<WakeAlarmMetadata>(
                countdownDuration: Alarm.CountdownDuration(preAlert: nil,
                                                           postAlert: TimeInterval(snoozeMinutes * 60)),
                schedule: schedule,
                attributes: attributes)
            _ = try await manager.schedule(id: UUID(), configuration: configuration)
        }
    }

    @available(iOS 26.0, *)
    private static func schedule(for ring: RingTime) -> Alarm.Schedule {
        let days: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return .relative(.init(time: .init(hour: ring.minute / 60, minute: ring.minute % 60),
                               repeats: .weekly(ring.weekdays.map { days[$0 - 1] })))
    }

    /// The alert and the snooze countdown. Titles follow the in-app language, not only the device's.
    @available(iOS 26.0, *)
    private static func attributes() -> AlarmAttributes<WakeAlarmMetadata> {
        var title = LocalizedStringResource("Time to wake up")
        title.locale = AppLanguage.activeLocale
        var snooze = LocalizedStringResource("Snooze")
        snooze.locale = AppLanguage.activeLocale
        var snoozing = LocalizedStringResource("Snoozing")
        snoozing.locale = AppLanguage.activeLocale
        let snoozeButton = AlarmButton(text: snooze, textColor: .white, systemImageName: "zzz")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title, secondaryButton: snoozeButton,
                                            secondaryButtonBehavior: .countdown)
        } else {
            var stop = LocalizedStringResource("Stop")
            stop.locale = AppLanguage.activeLocale
            alert = AlarmPresentation.Alert(title: title,
                                            stopButton: AlarmButton(text: stop, textColor: .white,
                                                                    systemImageName: "stop.circle"),
                                            secondaryButton: snoozeButton,
                                            secondaryButtonBehavior: .countdown)
        }
        return AlarmAttributes(presentation: AlarmPresentation(alert: alert,
                                                               countdown: .init(title: snoozing)),
                               metadata: WakeAlarmMetadata(),
                               tintColor: StrandPalette.restColor)
    }
    #endif
}
