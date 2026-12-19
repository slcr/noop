#if os(iOS)
import Foundation
import ActivityKit

/// Live Activity attributes for an active live-HR / workout session. Shared between the app (which
/// starts/updates the activity) and the widget extension (which renders it on the Lock Screen and in
/// the Dynamic Island).
public struct NOOPActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var bpm: Int?
        public var recovery: Int?
        public var bonded: Bool
        // Effort / strain on NOOP's 0–100 axis (#446) — one more stat in the Dynamic Island expanded
        // region. OPTIONAL with a nil default so an activity started by an older build still decodes.
        public var effort: Int?
        // Richer Lock Screen / Dynamic Island glance fields. All OPTIONAL with nil defaults so an
        // activity started by an older build still decodes cleanly.
        public var effortDisplay: String?
        public var zone: Int?
        public var batteryPct: Int?
        public var charging: Bool?
        public var hrv: Int?
        public var restingHr: Int?
        public var sparkline: [Int]?

        public init(bpm: Int?, recovery: Int?, bonded: Bool, effort: Int? = nil,
                    effortDisplay: String? = nil, zone: Int? = nil,
                    batteryPct: Int? = nil, charging: Bool? = nil,
                    hrv: Int? = nil, restingHr: Int? = nil,
                    sparkline: [Int]? = nil) {
            self.bpm = bpm
            self.recovery = recovery
            self.bonded = bonded
            self.effort = effort
            self.effortDisplay = effortDisplay
            self.zone = zone
            self.batteryPct = batteryPct
            self.charging = charging
            self.hrv = hrv
            self.restingHr = restingHr
            self.sparkline = sparkline
        }
    }

    /// Static title shown for the session.
    public var title: String
    /// Pre-localized short labels for the score rings (the widget extension has no string catalog).
    public var chargeLabel: String?
    public var effortLabel: String?

    public init(title: String = "Live HR", chargeLabel: String? = nil, effortLabel: String? = nil) {
        self.title = title
        self.chargeLabel = chargeLabel
        self.effortLabel = effortLabel
    }
}
#endif
