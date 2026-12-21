import SwiftUI
import StrandDesign
import StrandAnalytics

// MARK: - Snapshot

/// The latest weekly Body Age row and its stored per-factor breakdown (BodyAgeWeekly). Everything here is
/// read back from the same Saturday's rows, so the factors always add up to the number they explain.
struct BodyAgeSnapshot: Equatable {
    struct Factor: Equatable, Identifiable {
        let key: String
        /// Years this factor adds (positive) or takes off (negative).
        let years: Double
        /// The factor's 7-day input (bpm, ms, hours, 0–1 regularity, steps), when stored.
        let input: Double?
        var id: String { key }
    }

    /// The Saturday this value is "as of" ("yyyy-MM-dd").
    let day: String
    let bodyAge: Double
    /// The previous Saturday's value on this week's factors, when one exists (`BodyAgeWeekly.comparable`).
    let previous: Double?
    /// Ordered by impact, largest first. Empty for rows written before the breakdown was stored.
    let factors: [Factor]

    @MainActor
    static func load(_ repo: Repository) async -> BodyAgeSnapshot? {
        let series = await repo.exploreSeries(key: BodyAgeWeekly.bodyAgeKey, source: "my-whoop", days: 400)
        guard let latest = series.last else { return nil }
        let prevDay = BodyAgeWeekly.shift(latest.day, by: -7)
        var factors: [Factor] = []
        var before: [String: Double] = [:]
        for key in BodyAgeWeekly.factorKeys {
            let years = await repo.exploreSeries(key: BodyAgeWeekly.yearsKey(key), source: "my-whoop", days: 400)
            before[key] = years.last { $0.day == prevDay }?.value
            guard let y = years.last(where: { $0.day == latest.day })?.value else { continue }
            let inputs = await repo.exploreSeries(key: BodyAgeWeekly.inputKey(key), source: "my-whoop", days: 400)
            factors.append(Factor(key: key, years: y, input: inputs.last { $0.day == latest.day }?.value))
        }
        let latestYears = Dictionary(uniqueKeysWithValues: factors.map { ($0.key, $0.years) })
        let previous = series.last { $0.day == prevDay }.map {
            BodyAgeWeekly.comparable(previous: $0.value, years: before, with: latestYears)
        }
        factors.sort { abs($0.years) > abs($1.years) }
        return BodyAgeSnapshot(day: latest.day, bodyAge: latest.value, previous: previous, factors: factors)
    }

    /// Whole days until the next Saturday's value, counted from today. Zero or less means this week's
    /// value has not been written yet (too few inputs so far).
    @MainActor var daysUntilNextUpdate: Int? {
        guard let next = BodyAgeWeekly.shift(day, by: 7),
              let nextDate = Self.date(next), let today = Self.date(Repository.dayString(Date())) else { return nil }
        return Calendar.current.dateComponents([.day], from: today, to: nextDate).day
    }

    static func date(_ day: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        return f.date(from: day)
    }
}

// MARK: - Formatting

enum BodyAgeFormat {
    static func years(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(1)))
    }

    /// "1.6 years older" / "2.1 years younger" / "about your age".
    static func deltaLine(bodyAge: Double, chronoAge: Double) -> String {
        let d = bodyAge - chronoAge
        let n = years(abs(d))
        if abs(d) < 0.05 { return String(localized: "about your age") }
        return d > 0 ? String(localized: "\(n) years older") : String(localized: "\(n) years younger")
    }

    /// Signed years for a factor row: "+0.8 yrs" / "−1.2 yrs".
    static func signedYears(_ v: Double) -> String {
        let n = years(abs(v))
        if abs(v) < 0.05 { return String(localized: "\(years(0)) yrs") }
        return v > 0 ? String(localized: "+\(n) yrs") : String(localized: "−\(n) yrs")
    }

    static func label(_ key: String) -> String {
        switch key {
        case "rhr":         return String(localized: "Resting heart rate")
        case "hrv":         return String(localized: "Heart-rate variability")
        case "sleep":       return String(localized: "Sleep duration")
        case "consistency": return String(localized: "Sleep regularity")
        case "steps":       return String(localized: "Daily steps")
        case "vo2max":      return String(localized: "Cardio fitness")
        case "strength":    return String(localized: "Strength training")
        case "alcohol":     return String(localized: "Alcohol")
        case "smoking":     return String(localized: "Smoking")
        default:            return key
        }
    }

    static func icon(_ key: String) -> String {
        switch key {
        case "rhr":         return "heart"
        case "hrv":         return "waveform.path.ecg"
        case "sleep":       return "moon.stars"
        case "consistency": return "clock"
        case "steps":       return "figure.walk"
        case "vo2max":      return "lungs"
        case "strength":    return "dumbbell"
        case "alcohol":     return "wineglass"
        case "smoking":     return "smoke"
        default:            return "circle"
        }
    }

    /// The factor's 7-day value and the reference it is compared with, e.g. "58 bpm · reference 65 bpm".
    static func detail(_ key: String, input: Double?, age: Int) -> String {
        let ref: String
        switch key {
        case "rhr":         ref = String(localized: "\(65) bpm")
        case "hrv":         ref = String(localized: "\(Int(VitalityEngine.rmssdNorm(forAge: Double(age)).rounded())) ms")
        case "sleep":       ref = String(localized: "7–8 h")
        case "consistency": ref = 0.75.formatted(.percent.precision(.fractionLength(0)))
        case "steps":       ref = String(localized: "\(7000.formatted())+ steps")
        // No published population value to hold these against, so the value stands alone.
        case "vo2max", "strength", "alcohol", "smoking":
            return input.map { value(key, $0) } ?? ""
        default:            ref = ""
        }
        guard let v = input else { return String(localized: "Reference \(ref)") }
        return String(localized: "\(value(key, v)) · reference \(ref)")
    }

    /// A factor's input in its own unit: "58 bpm", "7h 20m", "82%".
    static func value(_ key: String, _ v: Double) -> String {
        switch key {
        case "rhr":         return String(localized: "\(Int(v.rounded())) bpm")
        case "hrv":         return String(localized: "\(Int(v.rounded())) ms")
        case "sleep":
            return Duration.seconds(v * 3600).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        case "consistency": return v.formatted(.percent.precision(.fractionLength(0)))
        case "steps":       return String(localized: "\(Int(v.rounded()).formatted()) steps")
        case "vo2max":      return String(localized: "\(Int(v.rounded())) ml/kg/min")
        case "strength":    return String(localized: "\(Int(v.rounded())) min a week")
        case "alcohol":     return String(localized: "\(Int(v.rounded())) drinks a week")
        case "smoking":     return (VitalityEngine.Smoking(rawValue: Int(v)) ?? .never).title
        default:            return v.formatted()
        }
    }

}

// MARK: - Trends card (dial + breakdown)

/// The weekly Body Age card: a dial around your age with the body-age marker, the change from last week,
/// when the next weekly value lands, and what is driving it. Taps through to the Body Age history.
struct BodyAgeTrendsCard: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var profile: ProfileStore
    @State private var snapshot: BodyAgeSnapshot?

    var body: some View {
        Group {
            if let s = snapshot, profile.age > 0 {
                NavigationLink(value: TabRoute.metric(BodyAgeWeekly.bodyAgeKey)) {
                    card(s, chronoAge: Double(profile.age))
                }
                .buttonStyle(LiquidPressStyle())
                .accessibilityHint(Text(String(localized: "Opens your Body Age history.")))
            }
        }
        .task(id: repo.refreshSeq) { snapshot = await BodyAgeSnapshot.load(repo) }
    }

    private func card(_ s: BodyAgeSnapshot, chronoAge: Double) -> some View {
        // No card tint: a hue wash over the surface greys the ramp colours inside it.
        NoopCard {
            VStack(spacing: NoopMetrics.space4) {
                VStack(spacing: NoopMetrics.space1) {
                    Text("Body Age").font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
                    if let d = BodyAgeSnapshot.date(s.day) {
                        Text("As of \(d.formatted(.dateTime.month(.wide).day()))")
                            .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                BodyAgeDial(chronoAge: chronoAge, bodyAge: s.bodyAge, previous: s.previous)
                if let n = s.daysUntilNextUpdate {
                    Text(nextUpdateLine(n))
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                }
                if !s.factors.isEmpty {
                    Divider().overlay(StrandPalette.hairline)
                    BodyAgeFactorList(factors: s.factors, age: profile.age)
                }
                Text("A wellness estimate from the week up to this Saturday, not a clinical biological age.")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func nextUpdateLine(_ n: Int) -> String {
        switch n {
        case ...0: return String(localized: "This week's update needs a few more days of data")
        case 1:    return String(localized: "Next update tomorrow")
        default:   return String(localized: "Next update in \(n) days")
        }
    }
}

// MARK: - Dial

/// A lower arc spanning your age ± a few years: your age at the bottom, the body-age marker to the left
/// (younger) or right (older), the number and the week-over-week change in the middle.
struct BodyAgeDial: View {
    let chronoAge: Double
    let bodyAge: Double
    let previous: Double?
    private var tone: AgeTone { AgeTone(delta: bodyAge - chronoAge) }

    /// Half the arc's span in years: at least 5, widened so the marker always fits.
    private var half: Double { max(5, (abs(bodyAge - chronoAge) + 1).rounded(.up)) }
    private static let arcStart = 10.0, arcEnd = 170.0   // degrees, 0 = 3 o'clock, clockwise on screen

    private func angle(_ v: Double) -> Double {
        let t = max(-1, min(1, (v - chronoAge) / half))
        return 90 - t * (Self.arcEnd - 90)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let r = w / 2 - 14
            let c = CGPoint(x: w / 2, y: h - r - 30)
            ZStack {
                Canvas { ctx, _ in draw(&ctx, center: c, radius: r) }
                    .accessibilityHidden(true)
                Text(BodyAgeFormat.years(chronoAge - half)).modifier(DialLabel())
                    .rotationEffect(.degrees(58))
                    .position(point(c, r - 32, 157))
                Text(BodyAgeFormat.years(chronoAge + half)).modifier(DialLabel())
                    .rotationEffect(.degrees(-58))
                    .position(point(c, r - 32, 23))
                Text(BodyAgeFormat.years(chronoAge))
                    .font(StrandFont.captionNumber.weight(.semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .position(point(c, r + 24, 90))
                center.position(x: c.x, y: c.y - r * 0.02)
            }
        }
        .aspectRatio(1.15, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Body Age \(BodyAgeFormat.years(bodyAge)), \(BodyAgeFormat.deltaLine(bodyAge: bodyAge, chronoAge: chronoAge))"))
    }

    private var center: some View {
        VStack(spacing: NoopMetrics.space2) {
            Text(BodyAgeFormat.years(bodyAge))
                .font(StrandFont.number(64, weight: .bold))
                .foregroundStyle(numberStyle)
                .contentTransition(.numericText())
            Text(BodyAgeFormat.deltaLine(bodyAge: bodyAge, chronoAge: chronoAge))
                .font(StrandFont.headline).foregroundStyle(tone.text)
            // Without a previous week the chip's space is still reserved, so the number sits at the same
            // height on every card instead of dropping toward the arc.
            if let previous { BodyAgeWeekChip(change: bodyAge - previous) } else { BodyAgeWeekChip(change: 0).hidden() }
        }
    }

    /// The number in one hue, deep at the top to saturated at the bottom; never through grey or black.
    private var numberStyle: AnyShapeStyle {
        tone == .neutral ? AnyShapeStyle(StrandPalette.textPrimary)
            : AnyShapeStyle(LinearGradient(colors: [tone.text, tone.tip], startPoint: .top, endPoint: .bottom))
    }

    private func point(_ c: CGPoint, _ radius: CGFloat, _ deg: Double) -> CGPoint {
        let a = deg * .pi / 180
        return CGPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
    }

    private func arc(_ c: CGPoint, _ radius: CGFloat, from a: Double, to b: Double) -> Path {
        var p = Path()
        // SwiftUI's y axis points down, so `clockwise: false` sweeps clockwise on screen (through the bottom).
        p.addArc(center: c, radius: radius, startAngle: .degrees(min(a, b)), endAngle: .degrees(max(a, b)),
                 clockwise: false)
        return p
    }

    private func draw(_ ctx: inout GraphicsContext, center c: CGPoint, radius r: CGFloat) {
        // Track.
        ctx.stroke(arc(c, r, from: Self.arcStart, to: Self.arcEnd),
                   with: .color(StrandPalette.surfaceInset),
                   style: StrokeStyle(lineWidth: 26, lineCap: .round))
        // Ticks: one per 1/60 of the span, a longer one every tenth.
        for i in 0...60 {
            let deg = Self.arcStart + (Self.arcEnd - Self.arcStart) * Double(i) / 60
            let major = i % 10 == 0
            var p = Path()
            p.move(to: point(c, r - (major ? 7 : 4), deg))
            p.addLine(to: point(c, r + (major ? 7 : 4), deg))
            ctx.stroke(p, with: .color(StrandPalette.textTertiary.opacity(major ? 0.45 : 0.25)), lineWidth: 1)
        }
        // Segment from your age to your body age.
        let a0 = angle(chronoAge), a1 = angle(bodyAge)
        // Opaque OKLCH ramp from the midtone at your age to the tip at your body age (no alpha over the
        // grey track, which is what read muddy).
        let p0 = point(c, r, a0), p1 = point(c, r, a1)
        let stops = Array(tone.ramp.suffix(2))
        ctx.stroke(arc(c, r, from: a0, to: a1),
                   with: .linearGradient(Gradient(colors: stops), startPoint: p0, endPoint: p1),
                   style: StrokeStyle(lineWidth: 16, lineCap: .round))
        // Your age: a small white dot with a hairline so it holds on a light track.
        let dot0 = Path(ellipseIn: CGRect(x: p0.x - 5, y: p0.y - 5, width: 10, height: 10))
        ctx.fill(dot0, with: .color(.white))
        ctx.stroke(dot0, with: .color(.black.opacity(0.12)), lineWidth: 0.5)
        // Body age: a tint dot in a white ring.
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.18), radius: 3, y: 1))
            layer.fill(Path(ellipseIn: CGRect(x: p1.x - 10, y: p1.y - 10, width: 20, height: 20)), with: .color(.white))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: p1.x - 6, y: p1.y - 6, width: 12, height: 12)), with: .color(tone.tip))
    }
}

/// The week-over-week pill.
struct BodyAgeWeekChip: View {
    let change: Double

    /// "▼ −1.2 from last week". Lower is better, so a drop reads green.
    var body: some View {
        let flat = abs(change) < 0.05
        let color = AgeTone(delta: change).text
        return HStack(spacing: NoopMetrics.space1) {
            if !flat {
                Image(systemName: change < 0 ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
            }
            Text(flat ? String(localized: "No change from last week")
                      : String(localized: "\(BodyAgeFormat.signedYears(change)) from last week"))
                .font(StrandFont.footnote.weight(.semibold))
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .padding(.horizontal, NoopMetrics.space3)
        .padding(.vertical, NoopMetrics.space1 + 2)
        .background(Capsule().fill(StrandPalette.surfaceRaised))
        .overlay(Capsule().strokeBorder(StrandPalette.hairline, lineWidth: 0.5))
    }

}

private struct DialLabel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(StrandFont.captionNumber.weight(.semibold))
            .foregroundStyle(StrandPalette.textTertiary)
    }
}

// MARK: - Factor breakdown

/// What is moving Body Age: one row per factor with its 7-day value, the reference, and the years it adds
/// or takes off, drawn as a bar either side of a centre line (left = younger, right = older).
struct BodyAgeFactorList: View {
    let factors: [BodyAgeSnapshot.Factor]
    let age: Int
    /// Each factor's change in years from the week before, by key. Rows without one show none.
    var changes: [String: Double] = [:]

    var body: some View {
        let maxAbs = max(1, factors.map { abs($0.years) }.max() ?? 1)
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Text("What's driving it").strandOverline()
            ForEach(factors) { f in
                row(f, maxAbs: maxAbs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ f: BodyAgeSnapshot.Factor, maxAbs: Double) -> some View {
        let tone = AgeTone(delta: f.years)
        return VStack(alignment: .leading, spacing: NoopMetrics.space1 + 2) {
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space2) {
                Image(icon: BodyAgeFormat.icon(f.key))
                    .font(StrandFont.glyph(13, weight: .medium))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(BodyAgeFormat.label(f.key))
                        .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textPrimary)
                    Text(BodyAgeFormat.detail(f.key, input: f.input, age: age))
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                }
                Spacer(minLength: NoopMetrics.space2)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(BodyAgeFormat.signedYears(f.years))
                        .font(StrandFont.bodyNumber).foregroundStyle(tone.text)
                    if let change = changes[f.key], abs(change) >= 0.05 {
                        Text("\(BodyAgeFormat.signedYears(change)) from last week")
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    }
                }
            }
            DivergingBar(value: f.years / maxAbs, tone: tone)
                .frame(height: 6)
                .padding(.leading, 18 + NoopMetrics.space2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A thin bar from the centre: left for negative values, right for positive. `value` is in −1…1.
private struct DivergingBar: View {
    let value: Double
    let tone: AgeTone

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, mid = w / 2
            let len = max(3, abs(value) * mid)
            ZStack(alignment: .leading) {
                Capsule().fill(StrandPalette.surfaceInset)
                Rectangle().fill(StrandPalette.hairlineStrong).frame(width: 1).offset(x: mid - 0.5)
                // Midtone at the centre line, saturated tip at the bar's end.
                Capsule().fill(LinearGradient(colors: Array(tone.ramp.suffix(2)),
                                              startPoint: value < 0 ? .trailing : .leading,
                                              endPoint: value < 0 ? .leading : .trailing))
                    .frame(width: len)
                    .offset(x: value < 0 ? mid - len : mid)
            }
        }
    }
}

// MARK: - Detail-screen section

/// The factor breakdown on the Body Age detail screen, read from the latest stored week.
struct BodyAgeFactorsSection: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var profile: ProfileStore
    @State private var snapshot: BodyAgeSnapshot?

    var body: some View {
        Group {
            if let s = snapshot, !s.factors.isEmpty {
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                        BodyAgeFactorList(factors: s.factors, age: profile.age)
                        Text("Each factor compares that week with a population reference. Together they add up to the difference from your age.")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .task(id: repo.refreshSeq) { snapshot = await BodyAgeSnapshot.load(repo) }
    }
}

// MARK: - Today card (new weekly value)

/// A compact Body Age card for Today, shown only while a newly counted week is fresh: from its Saturday
/// for three days, or until it is dismissed or opened. Same stored row as the Trends card.
struct BodyAgeTodayCard: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var profile: ProfileStore
    @State private var snapshot: BodyAgeSnapshot?
    /// The Saturday ("yyyy-MM-dd") last dismissed or opened. Per-device convenience only.
    @AppStorage("bodyAge.todaySeenDay") private var seenDay = ""

    /// How many days after its Saturday a new value stays on Today.
    private static let freshDays = 3

    private var visible: BodyAgeSnapshot? {
        guard let s = snapshot, profile.age > 0, s.day != seenDay,
              let date = BodyAgeSnapshot.date(s.day),
              let today = BodyAgeSnapshot.date(Repository.dayString(Date())),
              let age = Calendar.current.dateComponents([.day], from: date, to: today).day,
              (0..<Self.freshDays).contains(age) else { return nil }
        return s
    }

    var body: some View {
        VStack(spacing: 0) {
            // Always something on screen: `.task` never starts on an empty view, so the card could not load.
            Color.clear.frame(height: 0)
            if let s = visible {
                NavigationLink(value: TabRoute.metric(BodyAgeWeekly.bodyAgeKey)) {
                    card(s, chronoAge: Double(profile.age))
                }
                .buttonStyle(LiquidPressStyle())
                .simultaneousGesture(TapGesture().onEnded { seenDay = s.day })
                .accessibilityHint(Text(String(localized: "Opens your Body Age history.")))
                .transition(.opacity)
            }
        }
        // Hidden, it takes back the list spacing its empty row would add.
        .padding(.bottom, visible == nil ? -NoopMetrics.space3 : 0)
        .task(id: repo.refreshSeq) { snapshot = await BodyAgeSnapshot.load(repo) }
    }

    func card(_ s: BodyAgeSnapshot, chronoAge: Double) -> some View {
        let tone = AgeTone(delta: s.bodyAge - chronoAge)
        return NoopCard(padding: NoopMetrics.space2) {
            HStack(spacing: NoopMetrics.space2) {
                AgeBlob(tone: tone, framesPerSecond: 20) {
                    Text(BodyAgeFormat.years(s.bodyAge))
                        .font(StrandFont.number(15, weight: .bold)).foregroundStyle(StrandPalette.textPrimary)
                }
                .frame(width: 68, height: 68)
                VStack(alignment: .leading, spacing: 2) {
                    Text("New Body Age")
                        .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textPrimary)
                    Text(BodyAgeFormat.deltaLine(bodyAge: s.bodyAge, chronoAge: chronoAge))
                        .font(StrandFont.footnote).foregroundStyle(tone.text)
                }
                Spacer(minLength: NoopMetrics.space2)
                if let previous = s.previous, abs(s.bodyAge - previous) >= 0.05 {
                    TrendChip(text: BodyAgeFormat.signedYears(s.bodyAge - previous),
                              color: AgeTone(delta: s.bodyAge - previous).text)
                }
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { seenDay = s.day }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(String(localized: "Dismiss")))
            }
        }
    }
}
