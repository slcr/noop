import Foundation

/// The "live heart rate stopped" notice: when it shows, and when it must not.
///
/// While heart rate is meant to be recorded all the time (Continuous HRV capture) or a workout is running,
/// every reading moves ONE pending notification `quietInterval` ahead. It is only seen once readings stop,
/// for whatever reason: NOOP was closed, the link dropped, the strap came off or ran flat. Because iOS holds
/// it, it shows even when NOOP is no longer running to say so itself.
///
/// The words name the gap and not its cause, which nothing here can tell. They do not claim data is lost
/// either: the strap keeps its own history, and the next sync usually fills it in.
///
/// Pure, so `StrandTests` covers it; `LiveRecordingAlert` (iOS) schedules what this decides.
enum LiveRecordingAlertPolicy {
    static let identifier = "noop.liveRecordingStopped"
    static let quietInterval: TimeInterval = 30 * 60
    /// Readings come every second; moving the notification once a minute is enough.
    static let rearmInterval: TimeInterval = 60

    /// Nobody expects readings when nothing asked for them, or while the strap sits on its charger.
    static func isExpected(enabled: Bool, captureWanted: Bool, workoutRunning: Bool, charging: Bool?) -> Bool {
        enabled && (captureWanted || workoutRunning) && charging != true
    }

    /// Whether a reading at `now` should move the notification, last moved at `armedAt`.
    static func shouldRearm(armedAt: Date?, now: Date) -> Bool {
        guard let armedAt else { return true }
        return now.timeIntervalSince(armedAt) >= rearmInterval || now < armedAt
    }
}
