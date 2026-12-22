import Foundation

/// One local day's number, keyed by `WidgetSnapshot.localDayNumber` so a widget can tell which day it is for.
public struct DayValue: Codable, Equatable {
    public var day: Int
    public var value: Int

    /// The seven days ending on `today`, oldest first. A day without a reading stays nil.
    static func week(_ values: [DayValue], endingOn today: Int) -> [Int?] {
        let byDay = Dictionary(values.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
        return (today - 6...today).map { byDay[$0] }
    }

    /// The mean of a week's earlier days, to measure today against when no goal is set. nil without any.
    static func averageBeforeToday(_ week: [Int?]) -> Int? {
        let earlier = week.dropLast().compactMap { $0 }
        return earlier.isEmpty ? nil : earlier.reduce(0, +) / earlier.count
    }
}

/// The latest night, for the sleep widget.
public struct SleepGlance: Codable, Equatable {
    /// A stretch of one stage, in seconds from `bed`.
    public struct Segment: Codable, Equatable {
        public var stage: String
        public var start: Int
        public var end: Int
    }

    /// The local day the night ended on.
    public var day: Int
    public var bed: Date
    public var wake: Date
    public var asleepMin: Int
    public var needMin: Int
    public var deepMin: Int
    public var remMin: Int
    public var lightMin: Int
    public var awakeMin: Int
    /// Empty when the night has stage totals but no recorded timeline.
    public var segments: [Segment]
    /// Minutes asleep per night.
    public var nights: [DayValue]

    /// Minutes over (positive) or short of (negative) the need. Within five minutes counts as met.
    var balanceMin: Int {
        let difference = asleepMin - needMin
        return abs(difference) < 5 ? 0 : difference
    }
}

/// Today's steps, for the steps widget.
public struct StepsGlance: Codable, Equatable {
    public enum Source: String, Codable { case strap, phone, estimate }

    public var counts: [DayValue]
    /// nil when no steps goal is set.
    public var goal: Int?
    /// Where today's count came from.
    public var source: Source?
}

/// The latest vitals with the ranges the app judged them by, for the vitals widget.
public struct VitalsGlance: Codable, Equatable {
    public struct Reading: Codable, Equatable {
        public var key: String
        public var title: String
        public var symbol: String
        public var number: String
        public var unit: String
        public var value: Double
        public var lower: Double?
        public var upper: Double?
        /// Why there is no range yet.
        public var note: String?
    }

    /// The newest day any reading is from.
    public var day: Int
    public var readings: [Reading]
}

extension WidgetSnapshot {
    /// The night to show: last night's, or the one before while last night is still to come in. Older than
    /// that it is no longer news, and the widget says so instead.
    func currentSleep(now: Date, calendar: Calendar = .current) -> SleepGlance? {
        fresh(sleep, day: \.day, now: now, calendar: calendar)
    }

    /// Same rule as `currentSleep`.
    func currentVitals(now: Date, calendar: Calendar = .current) -> VitalsGlance? {
        fresh(vitals, day: \.day, now: now, calendar: calendar)
    }

    private func fresh<T>(_ glance: T?, day: KeyPath<T, Int>, now: Date, calendar: Calendar) -> T? {
        guard let glance else { return nil }
        let age = Self.localDayNumber(now, calendar: calendar) - glance[keyPath: day]
        return (0...1).contains(age) ? glance : nil
    }
}

extension WidgetSnapshot {
    /// Sample glances for the widget gallery only.
    static func sampleHeartRate(now: Date = Date()) -> [HrPoint] {
        let end = Int64(now.timeIntervalSince1970)
        return (0..<170).map { minute in
            let t = Double(minute)
            let walk = 34 * exp(-pow((t - 95) / 16, 2))
            return HrPoint(ts: end - Int64(169 - minute) * 60, bpm: Int(60 + 4 * sin(t / 9) + 2 * sin(t / 2.3) + walk))
        }
    }

    static func sampleStress(now: Date = Date()) -> [StressPoint] {
        let start = Int64(Calendar.current.startOfDay(for: now).timeIntervalSince1970)
        let levels: [Double?] = [0.4, 0.3, 0.3, 0.5, 0.9, 1.4, 1.8, nil, 1.6, 2.2, 1.7, 1.1]
        return levels.enumerated().map {
            StressPoint(ts: start + Int64($0.offset + 6) * 3600, level: $0.element, moving: $0.element == nil)
        }
    }

    static func sampleSleep(now: Date = Date()) -> SleepGlance {
        let today = localDayNumber(now)
        let wake = Calendar.current.startOfDay(for: now).addingTimeInterval(6.9 * 3_600)
        let plan: [(String, Int)] = [("light", 25), ("deep", 55), ("light", 40), ("rem", 20), ("light", 45),
                                     ("deep", 35), ("light", 30), ("rem", 35), ("awake", 8), ("light", 70),
                                     ("rem", 45), ("light", 42)]
        var clock = 0
        let segments = plan.map { stage, minutes in
            defer { clock += minutes * 60 }
            return SleepGlance.Segment(stage: stage, start: clock, end: clock + minutes * 60)
        }
        let nights = [431, 398, 465, 442, 476, 410, 442].enumerated().map { DayValue(day: today - 6 + $0, value: $1) }
        return SleepGlance(day: today, bed: wake.addingTimeInterval(-Double(clock)), wake: wake,
                           asleepMin: 442, needMin: 470, deepMin: 90, remMin: 100, lightMin: 252, awakeMin: 8,
                           segments: segments, nights: nights)
    }

    static func sampleSteps(now: Date = Date()) -> StepsGlance {
        let today = localDayNumber(now)
        let counts = [9_120, 6_480, 11_340, 7_905, 8_610, 10_220, 6_842].enumerated()
            .map { DayValue(day: today - 6 + $0, value: $1) }
        return StepsGlance(counts: counts, goal: 9_000, source: .strap)
    }

    static func sampleVitals(now: Date = Date()) -> VitalsGlance {
        func reading(_ key: String, _ title: String, _ symbol: String, _ number: String, _ unit: String,
                     _ value: Double, _ range: ClosedRange<Double>) -> VitalsGlance.Reading {
            .init(key: key, title: title, symbol: symbol, number: number, unit: unit, value: value,
                  lower: range.lowerBound, upper: range.upperBound)
        }
        return VitalsGlance(day: localDayNumber(now), readings: [
            reading("rhr", String(localized: "Resting HR"), "heart.fill", "52", "bpm", 52, 47...57),
            reading("hrv", "HRV", "waveform.path.ecg", "64", "ms", 64, 48...82),
            reading("resp", String(localized: "Breathing"), "lungs.fill", "14.8", "/min", 14.8, 13...16),
            reading("spo2", "SpO₂", "drop.fill", "97", "%", 97, 95...100),
            reading("skin", String(localized: "Temp"), "thermometer.medium", "35.4", "°C", 35.4, 33.6...35),
        ])
    }
}
