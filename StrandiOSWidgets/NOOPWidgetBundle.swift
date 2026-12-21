import WidgetKit
import SwiftUI

/// The widget extension entry point. Bundles the glanceable widget, the live-HR Live Activity,
/// the K10 Coach brief widget (stored morning brief on Lock Screen / Home Screen), the
/// heart-rate trace widget (#1957), the stress curve widget (#2040), the sleep, steps and vitals widgets, the Lift Log session
/// Live Activity, the strap-sync Live Activity, the live-tracked workout Live Activity, the Quick Log shortcuts,
/// and the iPhone wake alarm's snooze countdown (iOS 26+).
@main
struct NOOPWidgetBundle: WidgetBundle {
    var body: some Widget {
        NOOPWidget()
        QuickLogWidget()
        NOOPLiveActivity()
        CoachBriefWidget()
        HeartRateWidget()
        StressWidget()
        SleepWidget()
        StepsWidget()
        VitalsWidget()
        LiftLiveActivity()
        SyncLiveActivity()
        WorkoutLiveActivity()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            WakeAlarmLiveActivity()
        }
        #endif
    }
}
