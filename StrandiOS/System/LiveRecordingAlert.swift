#if os(iOS)
import Combine
import Foundation
import UserNotifications

/// Schedules the notice `LiveRecordingAlertPolicy` describes. Attached once at launch, like `SyncKeepAwake`.
@MainActor
final class LiveRecordingAlert {
    static let shared = LiveRecordingAlert()

    private var cancellables = Set<AnyCancellable>()
    private var armedAt: Date?
    private weak var model: AppModel?
    private weak var lift: LiftSessionController?

    private init() {}

    func attach(to model: AppModel, lift: LiftSessionController) {
        self.model = model
        self.lift = lift
        cancellables = []
        model.live.$heartRate
            .compactMap { $0 }
            .filter { $0 > 0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.readingArrived() } }
            .store(in: &cancellables)
        // Anything that ends the expectation withdraws the notice at once, not at the next reading: there may
        // be no next reading. The hop lets the published value land before it is read.
        Publishers.MergeMany(
            model.live.$charging.map { _ in () }.eraseToAnyPublisher(),
            model.$activeWorkout.map { _ in () }.eraseToAnyPublisher(),
            model.behavior.$liveRecordingAlert.map { _ in () }.eraseToAnyPublisher(),
            model.ble.recordingWantChanged.eraseToAnyPublisher(),
            lift.changesSettled
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in MainActor.assumeIsolated { self?.withdrawIfNotExpected() } }
        .store(in: &cancellables)
    }

    private var isExpected: Bool {
        guard let model else { return false }
        return LiveRecordingAlertPolicy.isExpected(
            enabled: model.behavior.liveRecordingAlert,
            captureWanted: model.ble.recordingWanted,
            workoutRunning: model.activeWorkout != nil || lift?.isActive == true,
            charging: model.live.charging)
    }

    private func readingArrived() {
        guard isExpected else { return withdrawIfNotExpected() }
        let now = Date()
        guard LiveRecordingAlertPolicy.shouldRearm(armedAt: armedAt, now: now) else { return }
        armedAt = now
        let center = UNUserNotificationCenter.current()
        // Readings are back, so a notice already shown describes a gap that is over.
        center.removeDeliveredNotifications(withIdentifiers: [LiveRecordingAlertPolicy.identifier])
        let content = UNMutableNotificationContent()
        content.title = String(localized: "No live heart rate")
        content.body = String(localized: "NOOP has had no heart rate from your strap for 30 minutes. Open NOOP and check that the strap is on and charged.")
        center.add(UNNotificationRequest(
            identifier: LiveRecordingAlertPolicy.identifier, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: LiveRecordingAlertPolicy.quietInterval,
                                                       repeats: false)))
    }

    private func withdrawIfNotExpected() {
        guard armedAt != nil, !isExpected else { return }
        armedAt = nil
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [LiveRecordingAlertPolicy.identifier])
    }

    /// Asked when the switch is turned on, the way every other notification switch asks.
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}
#endif
