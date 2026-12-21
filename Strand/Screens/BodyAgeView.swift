import SwiftUI
import Charts
import StrandDesign
import StrandAnalytics

// MARK: - Screen

/// The Body Age page: the orb with this week's value, the pace of aging, body age against your age over
/// the stored weeks, the 20-year outlook, a what-if on each input, and what is driving the number.
/// Everything is read from the stored weekly rows (`BodyAgeHistory`); only the what-if prices a change,
/// with the engine that scored the week.
struct BodyAgeView: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var profile: ProfileStore
    @EnvironmentObject var intelligence: IntelligenceEngine
    @State private var history: BodyAgeHistory?
    /// What-if input values by factor key. Empty means the stored week as it is.
    @State private var overrides: [String: Double] = [:]
    @State private var filledHistory = false

    var body: some View {
        ScreenScaffold(title: "Body Age", topBackground: liquidScaffoldSky(height: 380),
                       topBackgroundScrollHeight: 380) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if profile.age <= 0 {
                    ComingSoon(what: "Add your date of birth in Settings to see your Body Age.", symbol: "figure.stand")
                } else if let history, let latest = history.latest {
                    BodyAgePage(history: history, latest: latest, chronoAge: Double(profile.age),
                                dateOfBirth: profile.dateOfBirth, overrides: $overrides)
                } else if history != nil {
                    ComingSoon(what: "Body Age needs a week with at least three of resting heart rate, HRV, sleep and steps.",
                               symbol: "figure.stand")
                } else {
                    ComingSoon(what: "Reading your Body Age…", symbol: "figure.stand")
                }
            }
        }
        .task(id: repo.refreshSeq) { await load() }
    }

    private func load() async {
        let loaded = await BodyAgeHistory.load(repo)
        show(loaded)
        // Weeks from before Body Age existed are filled in once per visit, then read back.
        guard !filledHistory else { return }
        filledHistory = true
        if await intelligence.fillBodyAgeHistory() > 0 { show(await BodyAgeHistory.load(repo)) }
    }

    private func show(_ loaded: BodyAgeHistory) {
        // A what-if belongs to the week it was set on.
        if loaded.latest?.day != history?.latest?.day { overrides = [:] }
        history = loaded
    }
}

// MARK: - Page

/// The page content for a loaded history. Takes plain values so it renders the same in the app, in
/// previews and in a snapshot.
struct BodyAgePage: View {
    let history: BodyAgeHistory
    let latest: BodyAgeHistory.Week
    let chronoAge: Double
    let dateOfBirth: Date
    @Binding var overrides: [String: Double]

    private var tone: AgeTone { AgeTone(delta: latest.bodyAge - chronoAge) }
    private var changes: [String: Double] { BodyAgeWhatIf.changes(latest, age: chronoAge, overrides: overrides) }
    private var whatIfAge: Double { BodyAgeWhatIf.bodyAge(latest, age: chronoAge, overrides: overrides) }

    /// Today's gap carried forward, with the band of the recent weeks round it.
    private func outlook(from bodyAge: Double) -> [BodyAgeOutlook.Point] {
        BodyAgeOutlook.outlook(chronoAge: chronoAge, offset: bodyAge - chronoAge,
                               spread: history.recentSpread()?.range)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
            hero
            paceCard
            if history.weeks.count >= 2 { historyCard }
            outlookCard
            if !BodyAgeWhatIf.keys(latest).isEmpty { whatIfCard }
            if !latest.years.isEmpty { factorsCard }
            allValuesLink
            Text("A wellness estimate from the week up to this Saturday, not a clinical biological age.")
                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: NoopMetrics.space3) {
            Text("As of \(latest.date.formatted(.dateTime.month(.wide).day()))")
                .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
            AgeOrb(tone: tone) {
                VStack(spacing: NoopMetrics.space1) {
                    Text(BodyAgeFormat.years(latest.bodyAge))
                        .font(StrandFont.number(68, weight: .bold))
                        .foregroundStyle(StrandPalette.onDarkPrimary)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    Text("Body Age")
                        .font(StrandFont.overline).tracking(StrandFont.overlineTracking).textCase(.uppercase)
                        .foregroundStyle(StrandPalette.onDarkSecondary)
                    Text(BodyAgeFormat.deltaLine(bodyAge: latest.bodyAge, chronoAge: chronoAge))
                        .font(StrandFont.headline)
                        .foregroundStyle(tone == .neutral ? StrandPalette.onDarkSecondary : tone.ramp[1])
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: 300)
            if let previous = history.previous {
                BodyAgeWeekChip(change: latest.bodyAge - previous.bodyAge)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Body Age \(BodyAgeFormat.years(latest.bodyAge)), \(BodyAgeFormat.deltaLine(bodyAge: latest.bodyAge, chronoAge: chronoAge))"))
    }

    // MARK: Pace

    private static func plain(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }
    private static func times(_ v: Double) -> String { plain(v) + "×" }

    private var paceCard: some View {
        let estimate = BodyAgeOutlook.pace(history.paceWeeks)
        return NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("Pace of aging").strandOverline()
                if let p = estimate, p.established {
                    let paceTone = AgeTone(delta: p.pace - 1)
                    HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space2) {
                        Text(Self.times(p.pace))
                            .font(StrandFont.number(40, weight: .bold))
                            .foregroundStyle(paceTone == .neutral ? StrandPalette.textPrimary : paceTone.text)
                        Text("real time").font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                    }
                    BodyAgePaceRuler(pace: p.pace, low: p.low, high: p.high, tone: paceTone)
                    Text("Over the last \(p.weeks) weeks your Body Age moved \(Self.plain(p.pace)) years for each calendar year, likely between \(Self.plain(p.low)) and \(Self.plain(p.high)).")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Not settled yet").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    let weeks = estimate?.weeks ?? 0, needed = estimate?.weeksNeeded ?? BodyAgeOutlook.minWeeks
                    ProgressView(value: Double(weeks), total: Double(max(1, weeks + needed)))
                        .tint(StrandPalette.accent)
                    Text("Pace compares your weekly Body Age with the calendar. Weeks so far: \(weeks). About \(needed) more are needed to tell a trend from week-to-week noise.")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: History

    private struct HistoryPoint: Identifiable {
        let date: Date
        let bodyAge: Double
        let age: Double
        var id: Date { date }
    }

    private var lineColor: Color { tone == .neutral ? StrandPalette.textPrimary : tone.text }

    private var historyCard: some View {
        let points = history.weeks.map {
            HistoryPoint(date: $0.date, bodyAge: $0.bodyAge,
                         age: Double(ProfileStore.years(from: dateOfBirth, to: $0.date)))
        }
        let values = points.flatMap { [$0.bodyAge, $0.age] }
        let lo = (values.min() ?? 0) - 1, hi = (values.max() ?? 1) + 1
        return NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("Body Age and your age").strandOverline()
                Chart {
                    ForEach(points) { p in
                        LineMark(x: .value("Week", p.date), y: .value("Years", p.age),
                                 series: .value("Series", "age"))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                    ForEach(points) { p in
                        LineMark(x: .value("Week", p.date), y: .value("Years", p.bodyAge),
                                 series: .value("Series", "body"))
                            .foregroundStyle(lineColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                    if let last = points.last {
                        PointMark(x: .value("Week", last.date), y: .value("Years", last.bodyAge))
                            .foregroundStyle(lineColor)
                    }
                }
                .chartYScale(domain: lo...hi)
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
                .frame(height: 180)
                .accessibilityLabel(Text("Body Age and your age"))
                legend
            }
        }
    }

    private var legend: some View { legend(line: lineColor, showsStored: false) }

    /// The key under a chart: the body-age line, the dashed age line and, during a what-if, the grey
    /// line of the stored week.
    private func legend(line: Color, showsStored: Bool) -> some View {
        HStack(spacing: NoopMetrics.space4) {
            HStack(spacing: NoopMetrics.space1 + 2) {
                Capsule().fill(line).frame(width: 16, height: 3)
                Text(showsStored ? String(localized: "What if") : String(localized: "Body Age"))
            }
            if showsStored {
                HStack(spacing: NoopMetrics.space1 + 2) {
                    Capsule().fill(StrandPalette.textTertiary).frame(width: 16, height: 2)
                    Text("This week")
                }
            }
            HStack(spacing: NoopMetrics.space1 + 2) {
                Line().stroke(StrandPalette.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: 16, height: 3)
                Text("Your age")
            }
        }
        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
    }

    // MARK: Outlook

    private var outlookCard: some View {
        let active = !changes.isEmpty
        let points = outlook(from: active ? whatIfAge : latest.bodyAge)
        let stored = active ? outlook(from: latest.bodyAge) : []
        let end = points[points.count - 1]
        let values = (points + stored).flatMap { [$0.age, $0.low, $0.high] }
        let lo = ((values.min() ?? 0) - 2).rounded(.down), hi = ((values.max() ?? 1) + 2).rounded(.up)
        let color = AgeTone(delta: end.bodyAge - end.age)
        let stroke = color == .neutral ? StrandPalette.textPrimary : color.text
        return NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("In 20 years").strandOverline()
                HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space2) {
                    Text(BodyAgeFormat.years(end.bodyAge))
                        .font(StrandFont.number(40, weight: .bold)).foregroundStyle(stroke)
                        .contentTransition(.numericText())
                    Text("Body Age at \(Int(end.age.rounded()))")
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                }
                Text(outlookLine(end, whatIf: active))
                    .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Chart {
                    ForEach(points) { p in
                        AreaMark(x: .value("Year", p.year), yStart: .value("Low", p.low), yEnd: .value("High", p.high))
                            .foregroundStyle(stroke.opacity(0.16))
                    }
                    ForEach(points) { p in
                        LineMark(x: .value("Year", p.year), y: .value("Years", p.age), series: .value("Series", "age"))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                    ForEach(stored) { p in
                        LineMark(x: .value("Year", p.year), y: .value("Years", p.bodyAge), series: .value("Series", "stored"))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5))
                    }
                    ForEach(points) { p in
                        LineMark(x: .value("Year", p.year), y: .value("Years", p.bodyAge), series: .value("Series", "body"))
                            .foregroundStyle(stroke)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
                .chartXScale(domain: 0...20)
                .chartYScale(domain: lo...hi)
                .chartXAxis {
                    AxisMarks(values: [0, 10, 20]) { value in
                        AxisGridLine()
                        AxisValueLabel(anchor: value.index == 0 ? .topLeading : (value.index == 2 ? .topTrailing : .top)) {
                            switch value.as(Int.self) {
                            case 0: Text("Now")
                            case 10: Text("+10 yr")
                            default: Text("+20 yr")
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
                .frame(height: 190)
                .animation(.easeOut(duration: 0.2), value: whatIfAge)
                .accessibilityLabel(Text(outlookLine(end, whatIf: active)))
                legend(line: stroke, showsStored: active)
                Text(history.recentSpread().map {
                    String(localized: "This week's gap carried forward. The shading is the range of your last \($0.weeks) weeks. An illustration, not a forecast.")
                } ?? String(localized: "This week's gap carried forward. An illustration, not a forecast."))
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func outlookLine(_ end: BodyAgeOutlook.Point, whatIf: Bool) -> String {
        // The gap opens the sentence, so "about your age" takes a capital.
        let line = BodyAgeFormat.deltaLine(bodyAge: end.bodyAge, chronoAge: end.age)
        let gap = line.prefix(1).localizedUppercase + line.dropFirst()
        if whatIf { return String(localized: "\(gap) at \(Int(end.age.rounded())), with your what-if.") }
        return String(localized: "\(gap) at \(Int(end.age.rounded())), if this week's habits hold.")
    }

    // MARK: What if

    private var whatIfCard: some View {
        let changes = changes
        let total = whatIfAge - latest.bodyAge
        return NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("What if").strandOverline()
                    Spacer()
                    if !changes.isEmpty {
                        Button("Reset") { withAnimation(.easeOut(duration: 0.2)) { overrides = [:] } }
                            .buttonStyle(.plain)
                            .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.accent)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space3) {
                    Text(BodyAgeFormat.years(whatIfAge))
                        .font(StrandFont.number(34, weight: .bold)).foregroundStyle(StrandPalette.textPrimary)
                        .contentTransition(.numericText())
                    Text(changes.isEmpty ? String(localized: "Move a slider to see what a change is worth.")
                                         : String(localized: "\(BodyAgeFormat.signedYears(total)) against this week"))
                        .font(StrandFont.subhead)
                        .foregroundStyle(changes.isEmpty ? StrandPalette.textSecondary : AgeTone(delta: total).text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(BodyAgeWhatIf.keys(latest), id: \.self) { key in
                    whatIfRow(key, change: changes[key])
                }
                Text("Each slider changes one of this week's values and prices it with the same model. Your stored Body Age stays as it is.")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func whatIfRow(_ key: String, change: Double?) -> some View {
        if let stored = latest.inputs[key], let spec = BodyAgeWhatIf.range(key) {
            let bounds = min(spec.range.lowerBound, stored)...max(spec.range.upperBound, stored)
            let value = Binding<Double>(
                get: { overrides[key] ?? stored },
                // Snapped to the step. Back on the stored value means no what-if for this factor.
                set: {
                    let snapped = min(bounds.upperBound, max(bounds.lowerBound, ($0 / spec.step).rounded() * spec.step))
                    overrides[key] = abs(snapped - stored) < spec.step / 2 ? nil : snapped
                })
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space2) {
                    Image(icon: BodyAgeFormat.icon(key))
                        .font(StrandFont.glyph(13, weight: .medium))
                        .foregroundStyle(StrandPalette.textSecondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(BodyAgeFormat.label(key))
                        .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: NoopMetrics.space2)
                    if let change {
                        Text(BodyAgeFormat.signedYears(change))
                            .font(StrandFont.captionNumber).foregroundStyle(AgeTone(delta: change).text)
                    }
                    Text(BodyAgeFormat.value(key, value.wrappedValue))
                        .font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
                }
                // No `step:` here: macOS draws a tick per step, hundreds of them. The binding snaps instead.
                Slider(value: value, in: bounds)
                    .tint(StrandPalette.accent)
                    .accessibilityLabel(Text(BodyAgeFormat.label(key)))
                    .accessibilityValue(Text(BodyAgeFormat.value(key, value.wrappedValue)))
            }
        }
    }

    // MARK: Factors

    private var factorsCard: some View {
        let factors = latest.years
            .map { BodyAgeSnapshot.Factor(key: $0.key, years: $0.value, input: latest.inputs[$0.key]) }
            .sorted { abs($0.years) != abs($1.years) ? abs($0.years) > abs($1.years) : $0.key < $1.key }
        var weekly: [String: Double] = [:]
        if let previous = history.previous {
            for (key, years) in latest.years { if let before = previous.years[key] { weekly[key] = years - before } }
        }
        return NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                BodyAgeFactorList(factors: factors, age: Int(chronoAge), changes: weekly)
                Text("Each factor compares that week with a population reference. Together they add up to the difference from your age.")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var allValuesLink: some View {
        if let metric = MetricCatalog.all.first(where: { $0.key == BodyAgeWeekly.bodyAgeKey }) {
            NavigationLink {
                MetricDetailView(metric: metric)
            } label: {
                NoopCard {
                    HStack {
                        Text("All weekly values")
                            .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(StrandPalette.textTertiary)
                    }
                }
            }
            .buttonStyle(LiquidPressStyle())
        }
    }
}

// MARK: - Pieces

/// A horizontal hairline, for the dashed legend swatch.
private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// The pace scale from −1× to 3×: a tick every tenth, the likely range as a band and the pace as a marker.
struct BodyAgePaceRuler: View {
    let pace: Double
    let low: Double
    let high: Double
    let tone: AgeTone

    private static let range = BodyAgeOutlook.displayRange
    private static func times(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) + "×" }

    var body: some View {
        VStack(spacing: NoopMetrics.space1 + 2) {
            HStack {
                Text("Slower")
                Spacer()
                Text("Faster")
            }
            .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            Canvas { ctx, size in
                let span = Self.range.upperBound - Self.range.lowerBound
                func x(_ v: Double) -> CGFloat { CGFloat((v - Self.range.lowerBound) / span) * (size.width - 2) + 1 }
                let band = CGRect(x: x(low), y: size.height * 0.2, width: max(3, x(high) - x(low)), height: size.height * 0.6)
                ctx.fill(Path(roundedRect: band, cornerRadius: 4),
                         with: .color((tone == .neutral ? StrandPalette.textTertiary : tone.tip).opacity(0.22)))
                for i in 0...40 {
                    let major = i % 10 == 0
                    let tx = x(Self.range.lowerBound + Double(i) * span / 40)
                    let half = size.height * (major ? 0.36 : 0.22)
                    var tick = Path()
                    tick.move(to: CGPoint(x: tx, y: size.height / 2 - half))
                    tick.addLine(to: CGPoint(x: tx, y: size.height / 2 + half))
                    ctx.stroke(tick, with: .color(StrandPalette.textTertiary.opacity(major ? 0.7 : 0.35)), lineWidth: 1)
                }
                var marker = Path()
                marker.move(to: CGPoint(x: x(pace), y: 1.5))
                marker.addLine(to: CGPoint(x: x(pace), y: size.height - 1.5))
                ctx.stroke(marker, with: .color(tone == .neutral ? StrandPalette.textPrimary : tone.tip),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            .frame(height: 34)
            .accessibilityHidden(true)
            HStack {
                Text(Self.times(Self.range.lowerBound))
                Spacer()
                Text(Self.times(1))
                Spacer()
                Text(Self.times(Self.range.upperBound))
            }
            .font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textTertiary)
        }
    }
}
