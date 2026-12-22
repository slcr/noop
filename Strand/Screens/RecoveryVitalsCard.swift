import SwiftUI
import StrandDesign

extension BodyVitalReading {
    var symbol: String {
        switch key {
        case "resp": "lungs.fill"
        case "spo2", "spo2raw": "drop.fill"
        case "rhr": "heart.fill"
        case "hrv": "waveform.path.ecg"
        default: "thermometer.medium"
        }
    }

    /// Short enough for a one-line row next to a range track.
    var compactTitle: String {
        switch key {
        case "resp": String(localized: "Breathing")
        case "spo2": "SpO₂"
        case "rhr": String(localized: "Resting HR")
        // The unit tells an absolute reading from a deviation.
        case "skin": String(localized: "Temp")
        default: label
        }
    }

    var metricRoute: TabRoute {
        switch key {
        case "resp": .metric("resp_rate")
        case "skin": .metric("skin_temp")
        default: .metric(key)
        }
    }

    /// The reading as a range row. nil without a value.
    var rangeItem: VitalRangeItem? {
        value.map {
            VitalRangeItem(id: key, title: compactTitle, symbol: symbol, number: format($0), unit: unit,
                           value: $0, range: comparison, note: nightsNote)
        }
    }

    /// The five recovery vitals that have a value, in the order the card and the widget list them.
    static func recoveryVitals(_ readings: [BodyVitalReading]) -> [BodyVitalReading] {
        ["rhr", "hrv", "resp", "spo2", "skin"].compactMap { key in
            readings.first { $0.key == key && $0.value != nil }
        }
    }
}

/// The recovery vitals as one line each on your own usual range, under a one-line verdict.
struct RecoveryVitalsCard: View {
    var body: some View {
        MonitorReadings { readings in
            let vitals = BodyVitalReading.recoveryVitals(readings)
            NoopCard {
                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recovery vitals").strandOverline()
                        Text(VitalRangeSummary.headline(vitals.compactMap(\.rangeItem))
                             ?? String(localized: "No vital signs available yet"))
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                    }
                    .padding(.bottom, 4)
                    ForEach(vitals) { reading in
                        if let item = reading.rangeItem {
                            NavigationLink(value: reading.metricRoute) {
                                VitalRangeRow(item)
                                    .frame(minHeight: 36)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
