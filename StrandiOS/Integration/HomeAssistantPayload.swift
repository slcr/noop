import Foundation
import WhoopStore

/// Converts the values already banked by NOOP into Home Assistant state updates.
/// Kept pure so sensor names, prefixes, units, device classes, and unavailable-value handling
/// can be verified without a strap.
enum HomeAssistantPayload {
    static let defaultPrefix = "noop"

    /// Normalize a user-supplied prefix (e.g. `"noop_chris"` or `"Chris Whoop"`) into a valid
    /// Home Assistant entity prefix (`[a-z0-9_]+`). Falls back to `"noop"` if nothing valid remains.
    static func sanitizePrefix(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out = ""
        var prevUnderscore = false
        for scalar in lowered.unicodeScalars {
            if (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 48 && scalar.value <= 57) {
                out.unicodeScalars.append(scalar)
                prevUnderscore = false
            } else if scalar == "_" || scalar == "-" || scalar == " " || scalar == "." {
                if !out.isEmpty && !prevUnderscore {
                    out.append("_")
                    prevUnderscore = true
                }
            }
        }
        while out.hasSuffix("_") { out.removeLast() }
        return out.isEmpty ? defaultPrefix : out
    }

    static func friendlyPrefix(for sanitizedPrefix: String) -> String {
        guard sanitizedPrefix != defaultPrefix else { return "NOOP" }
        let words = sanitizedPrefix
            .split(separator: "_")
            .map { part -> String in
                part.lowercased() == "noop" ? "NOOP" : part.prefix(1).uppercased() + part.dropFirst()
            }
        return words.joined(separator: " ")
    }

    static func states(
        day: DailyMetric?,
        latestSleep: CachedSleepSession? = nil,
        recentHeartRate: Int?,
        batterySoc: Double?,
        charging: Bool?,
        entityPrefix: String = defaultPrefix,
        strapModel: String? = nil,
        now: Date = Date()
    ) -> [HomeAssistantAPIClient.StateUpdate] {
        let prefix = sanitizePrefix(entityPrefix)
        let labelPrefix = friendlyPrefix(for: prefix)
        let iso = ISO8601DateFormatter()
        var result: [HomeAssistantAPIClient.StateUpdate] = []

        func add(
            _ id: String,
            _ name: String,
            _ value: String?,
            unit: String? = nil,
            deviceClass: String? = nil,
            icon: String? = nil,
            extra: [String: Any] = [:]
        ) {
            guard let value else { return }
            var attributes: [String: Any] = [
                "friendly_name": "\(labelPrefix) \(name)",
                "state_class": "measurement"
            ]
            if let dayKey = day?.day { attributes["noop_day"] = dayKey }
            if let unit { attributes["unit_of_measurement"] = unit }
            if let deviceClass { attributes["device_class"] = deviceClass }
            if let icon { attributes["icon"] = icon }
            for (k, v) in extra { attributes[k] = v }
            result.append(.init(entityID: "sensor.\(prefix)_\(id)", state: value, attributes: attributes))
        }

        func addTimestamp(_ id: String, _ name: String, _ date: Date?, icon: String? = nil) {
            guard let date else { return }
            var attributes: [String: Any] = [
                "friendly_name": "\(labelPrefix) \(name)",
                "device_class": "timestamp"
            ]
            if let dayKey = day?.day { attributes["noop_day"] = dayKey }
            if let icon { attributes["icon"] = icon }
            result.append(.init(entityID: "sensor.\(prefix)_\(id)", state: iso.string(from: date),
                                attributes: attributes))
        }

        func rounded(_ value: Double?, decimals: Int = 1) -> String? {
            guard let value, value.isFinite else { return nil }
            let scale = pow(10.0, Double(decimals))
            let v = (value * scale).rounded() / scale
            return String(v)
        }

        func hours(fromMinutes minutes: Double?) -> String? {
            guard let minutes, minutes.isFinite, minutes >= 0 else { return nil }
            return rounded(minutes / 60.0, decimals: 2)
        }

        if let day {
            add("recovery", "Recovery", rounded(day.recovery, decimals: 1),
                unit: "%", icon: "mdi:heart-pulse")
            add("strain", "Strain", rounded(day.strain, decimals: 1),
                icon: "mdi:fire")
            add("sleep_hours", "Sleep Hours", hours(fromMinutes: day.totalSleepMin),
                unit: "h", deviceClass: "duration", icon: "mdi:sleep")
            add("sleep_deep_hours", "Deep Sleep", hours(fromMinutes: day.deepMin),
                unit: "h", deviceClass: "duration", icon: "mdi:weather-night")
            add("sleep_rem_hours", "REM Sleep", hours(fromMinutes: day.remMin),
                unit: "h", deviceClass: "duration", icon: "mdi:eye-outline")
            add("sleep_light_hours", "Light Sleep", hours(fromMinutes: day.lightMin),
                unit: "h", deviceClass: "duration", icon: "mdi:sleep")
            add("sleep_efficiency", "Sleep Efficiency",
                day.efficiency.flatMap { $0.isFinite ? String(($0 * 1_000).rounded() / 10) : nil },
                unit: "%", icon: "mdi:bed-clock")
            add("sleep_disturbances", "Sleep Disturbances", day.disturbances.map(String.init),
                icon: "mdi:alert-circle-outline")

            var hrvExtra: [String: Any] = [:]
            if let sdnn = day.avgSdnn, sdnn.isFinite {
                hrvExtra["sdnn_ms"] = (sdnn * 10).rounded() / 10
            }
            add("hrv", "HRV", rounded(day.avgHrv, decimals: 1),
                unit: "ms", icon: "mdi:heart-pulse", extra: hrvExtra)
            add("resting_hr", "Resting HR", day.restingHr.map(String.init),
                unit: "bpm", icon: "mdi:heart")
            add("steps", "Steps", day.steps.map(String.init),
                unit: "steps", icon: "mdi:walk")
            add("active_calories", "Active Calories", rounded(day.activeKcalEst, decimals: 0),
                unit: "kcal", icon: "mdi:fire")
            add("spo2", "SpO2", rounded(day.spo2Pct, decimals: 1),
                unit: "%", icon: "mdi:water-percent")
            add("respiratory_rate", "Respiratory Rate", rounded(day.respRateBpm, decimals: 1),
                unit: "rpm", icon: "mdi:lungs")
            add("skin_temp", "Skin Temp", rounded(day.skinTempC, decimals: 2),
                unit: "°C", deviceClass: "temperature", icon: "mdi:thermometer")
            add("skin_temp_deviation", "Skin Temp Deviation", rounded(day.skinTempDevC, decimals: 2),
                unit: "°C", deviceClass: "temperature", icon: "mdi:thermometer")
        }

        if let latestSleep, latestSleep.endTs > latestSleep.effectiveStartTs {
            addTimestamp("sleep_start", "Sleep Start",
                         Date(timeIntervalSince1970: TimeInterval(latestSleep.effectiveStartTs)),
                         icon: "mdi:bed-clock")
            addTimestamp("sleep_end", "Sleep End",
                         Date(timeIntervalSince1970: TimeInterval(latestSleep.endTs)),
                         icon: "mdi:weather-sunset-up")
        }

        if let recentHeartRate, recentHeartRate > 0 {
            add("heart_rate", "Heart Rate", String(recentHeartRate),
                unit: "bpm", icon: "mdi:heart-pulse")
        }

        add("strap_battery", "Strap Battery",
            batterySoc.flatMap { $0.isFinite ? String(($0 * 10).rounded() / 10) : nil },
            unit: "%", deviceClass: "battery")

        result.append(.init(entityID: "sensor.\(prefix)_last_sync",
                            state: iso.string(from: now),
                            attributes: ["friendly_name": "\(labelPrefix) Last Sync",
                                         "device_class": "timestamp",
                                         "icon": "mdi:sync"]))

        var statusAttributes: [String: Any] = ["friendly_name": "\(labelPrefix) Status",
                                               "entity_prefix": prefix]
        if let dayKey = day?.day { statusAttributes["noop_day"] = dayKey }
        if let recentHeartRate, recentHeartRate > 0 { statusAttributes["heart_rate_bpm"] = recentHeartRate }
        if let strapModel, !strapModel.isEmpty { statusAttributes["strap_model"] = strapModel }
        result.append(.init(entityID: "sensor.\(prefix)_status", state: "ok",
                            attributes: statusAttributes))

        if let charging {
            var chargingAttrs: [String: Any] = [
                "friendly_name": "\(labelPrefix) Strap Charging",
                "device_class": "battery_charging"
            ]
            if let dayKey = day?.day { chargingAttrs["noop_day"] = dayKey }
            result.append(.init(entityID: "binary_sensor.\(prefix)_strap_charging",
                                state: charging ? "on" : "off",
                                attributes: chargingAttrs))
        }
        return result
    }
}
