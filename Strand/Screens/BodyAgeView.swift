import SwiftUI
import Charts
import StrandDesign
import StrandAnalytics

// MARK: - Screen

/// The Body Age page: the blob with this week's value, the pace of aging, body age against your age over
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
    @State private var asking = false
    @State private var planning = false
    @State private var plan = ActiveBodyAgePlan.stored()
    @State private var thisWeek: [String: Double] = [:]

    var body: some View {
        ScreenScaffold(title: showsPage ? nil : "Body Age", topBackground: AnyView(BodyAgeScene(tone: tone)),
                       topBackgroundScrollHeight: BodyAgeScene.height) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if profile.age <= 0 {
                    ComingSoon(what: "Add your date of birth in Settings to see your Body Age.", symbol: "hourglass")
                } else if let history, let latest = history.latest {
                    BodyAgePage(history: history, latest: latest, chronoAge: Double(profile.age),
                                dateOfBirth: profile.dateOfBirth, overrides: $overrides,
                                note: AnyView(CoachNoteCard(page: .bodyAge)),
                                plan: AnyView(planSection(latest)), onAnswers: { asking = true })
                    .sheet(isPresented: $planning) {
                        BodyAgePlanSheet(bodyAge: latest.bodyAge, age: Double(profile.age), inputs: latest.inputs,
                                         running: plan != nil) { plan = ActiveBodyAgePlan.stored() }
                    }
                } else if history != nil {
                    ComingSoon(what: "Body Age needs at least four days in one week, Sunday to Saturday, with three of these: resting heart rate, HRV, sleep and steps.",
                               symbol: "hourglass")
                } else {
                    ComingSoon(what: "Reading your Body Age…", symbol: "hourglass")
                }
            }
        }
        .task(id: repo.refreshSeq) { await load() }
        .sheet(isPresented: $asking) {
            LifestyleSheet {
                await intelligence.applyLifestyleAnswers()
                show(await BodyAgeHistory.load(repo))
            }
        }
    }

    @ViewBuilder private func planSection(_ latest: BodyAgeHistory.Week) -> some View {
        if let plan {
            BodyAgePlanCard(active: plan, values: thisWeek, today: Repository.dayString(Date())) { planning = true }
        } else if BodyAgePlanSheet.most(latest.inputs, age: Double(profile.age)) >= BodyAgePlanSheet.least {
            BodyAgePlanInvite { planning = true }
        }
    }

    private var tone: AgeTone {
        history?.latest.map { AgeTone(delta: $0.bodyAge - Double(profile.age)) } ?? .neutral
    }

    /// The page's hero carries the title over the backdrop, like the score pages.
    private var showsPage: Bool { profile.age > 0 && history?.latest != nil }

    private func load() async {
        let loaded = await BodyAgeHistory.load(repo)
        show(loaded)
        thisWeek = await BodyAgeThisWeek.load(repo)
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
    /// The coach's note, handed in so the page itself needs no coach.
    var note = AnyView(EmptyView())
    /// The weekly plan or the way in to one, handed in for the same reason.
    var plan = AnyView(EmptyView())
    /// Opens the questions the strap cannot answer.
    var onAnswers: (() -> Void)?

    private var hasAnswers: Bool { !VitalityEngine.answeredKeys.isDisjoint(with: latest.years.keys) }

    private var tone: AgeTone { AgeTone(delta: latest.bodyAge - chronoAge) }
    private var changes: [String: Double] { BodyAgeWhatIf.changes(latest, age: chronoAge, overrides: overrides) }
    private var whatIfAge: Double { BodyAgeWhatIf.bodyAge(latest, age: chronoAge, overrides: overrides) }

    /// Today's gap carried forward.
    private func outlook(from bodyAge: Double) -> [BodyAgeOutlook.Point] {
        BodyAgeOutlook.outlook(chronoAge: chronoAge, offset: bodyAge - chronoAge)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
            hero
            note
            measuresCard
            if !hasAnswers, let onAnswers { LifestyleInvite(action: onAnswers) }
            plan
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
        VStack(spacing: NoopMetrics.space1) {
            Text("Body Age")
                .font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("As of \(latest.date.formatted(.dateTime.month(.wide).day()))")
                .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textSecondary)
            AgeBlob(tone: tone) {
                VStack(spacing: NoopMetrics.space1) {
                    Text(BodyAgeFormat.years(latest.bodyAge))
                        .font(StrandFont.number(60, weight: .bold)).foregroundStyle(StrandPalette.textPrimary)
                    Text(BodyAgeFormat.deltaLine(bodyAge: latest.bodyAge, chronoAge: chronoAge))
                        .font(StrandFont.headline).foregroundStyle(tone.text)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: 170)
            }
            .frame(width: 300, height: 300)
            if let previous = history.previousAge {
                BodyAgeWeekChip(change: latest.bodyAge - previous)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, NoopMetrics.space4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Body Age \(BodyAgeFormat.years(latest.bodyAge)), \(BodyAgeFormat.deltaLine(bodyAge: latest.bodyAge, chronoAge: chronoAge))"))
    }

    // MARK: Vitality and pace

    private static func plain(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }
    private static func times(_ v: Double) -> String { plain(v) + "×" }

    /// Two pip rows in the style of the Trends averages: Vitality and pace.
    private var measuresCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space5) {
                if let vitality = latest.vitality {
                    measureRow("Vitality", symbol: "leaf", text: String(Int(vitality.rounded())), ramp: .age(tone),
                               note: String(localized: "50 is typical for your age. Higher means a younger Body Age.")) {
                        PipBar(value: vitality, segments: 44, tint: ScoreRamp.age(tone).tip, height: 12,
                               gradient: ScoreRamp.age(tone).gradient)
                    }
                }
                paceRow
            }
        }
    }

    @ViewBuilder private var paceRow: some View {
        let estimate = BodyAgeOutlook.pace(history.paceWeeks)
        if let p = estimate, p.established {
            let ramp = ScoreRamp.age(AgeTone(delta: p.pace - 1))
            measureRow("Pace of aging", symbol: "gauge.medium", text: Self.times(p.pace), ramp: ramp,
                       note: String(localized: "Over the last \(p.weeks) weeks your Body Age moved \(Self.plain(p.pace)) years for each calendar year, likely between \(Self.plain(p.low)) and \(Self.plain(p.high)).")) {
                VStack(spacing: NoopMetrics.space1) {
                    PipBar(value: p.pace, range: BodyAgeOutlook.displayRange, segments: 44, tint: ramp.tip,
                           height: 12, gradient: ramp.gradient)
                    HStack {
                        Text("Slower")
                        Spacer()
                        Text(Self.times(1))
                        Spacer()
                        Text("Faster")
                    }
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                }
            }
        } else {
            let weeks = estimate?.weeks ?? 0, needed = estimate.map(\.weeksNeeded) ?? BodyAgeOutlook.minWeeks
            let ramp = ScoreRamp(tint: StrandPalette.textTertiary)
            measureRow("Pace of aging", symbol: "gauge.medium", text: String(localized: "Not settled yet"), ramp: ramp,
                       note: needed.map { String(localized: "Pace compares your weekly Body Age with the calendar. Weeks so far: \(weeks). About \($0) more are needed to tell a trend from week-to-week noise.") }
                           ?? String(localized: "Pace compares your weekly Body Age with the calendar. Weeks so far: \(weeks). They differ too much from one another to show a trend.")) {
                PipBar(value: Double(weeks), range: 0...Double(max(1, weeks + (needed ?? 0))), segments: 44,
                       tint: ramp.tip, height: 12)
            }
        }
    }

    private func measureRow<Bar: View>(_ label: LocalizedStringKey, symbol: String, text: String, ramp: ScoreRamp,
                                       note: String, @ViewBuilder bar: () -> Bar) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            HStack(spacing: NoopMetrics.space2) {
                Image(icon: symbol)
                    .foregroundStyle(LinearGradient(colors: ramp.colors, startPoint: .top, endPoint: .bottom))
                    .frame(width: NoopMetrics.space5)
                    .accessibilityHidden(true)
                Text(label).font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textSecondary)
                Spacer()
                Text(text).font(StrandFont.number(21, weight: .semibold)).foregroundStyle(StrandPalette.textPrimary)
            }
            bar().accessibilityHidden(true)
            Text(note).font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Charts

    private struct HistoryPoint: Identifiable {
        let date: Date
        let bodyAge: Double
        let age: Double
        var id: Date { date }
    }

    private func area(_ ramp: ScoreRamp) -> LinearGradient {
        LinearGradient(colors: [ramp.tip.opacity(0.28), ramp.tip.opacity(0.02)], startPoint: .top, endPoint: .bottom)
    }
    private func line(_ ramp: ScoreRamp) -> LinearGradient {
        LinearGradient(gradient: ramp.gradient, startPoint: .leading, endPoint: .trailing)
    }
    private static let lineStroke = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
    private static let ageStroke = StrokeStyle(lineWidth: 1.5, dash: [4, 4])

    private var yearAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
            AxisGridLine().foregroundStyle(StrandPalette.hairline.opacity(0.4))
            AxisValueLabel().foregroundStyle(StrandPalette.textTertiary).font(StrandFont.footnote)
        }
    }

    private var historyCard: some View {
        let points = history.weeks.map {
            HistoryPoint(date: $0.date, bodyAge: $0.bodyAge,
                         age: Double(ProfileStore.years(from: dateOfBirth, to: $0.date)))
        }
        let ages = points.map(\.bodyAge)
        let all = ages + points.map(\.age)
        let lo = (all.min() ?? 0) - 1, hi = (all.max() ?? 1) + 1
        let ramp = ScoreRamp.age(tone)
        return ChartCard(title: "Body Age and your age") {
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("Week", p.date), yStart: .value("Years", lo), yEnd: .value("Years", p.bodyAge))
                        .foregroundStyle(area(ramp)).interpolationMethod(.monotone)
                }
                ForEach(points) { p in
                    LineMark(x: .value("Week", p.date), y: .value("Years", p.age), series: .value("Series", "age"))
                        .foregroundStyle(StrandPalette.textSecondary).lineStyle(Self.ageStroke)
                }
                ForEach(points) { p in
                    LineMark(x: .value("Week", p.date), y: .value("Years", p.bodyAge), series: .value("Series", "body"))
                        .foregroundStyle(line(ramp)).lineStyle(Self.lineStroke).interpolationMethod(.monotone)
                }
            }
            .chartYScale(domain: lo...hi)
            .chartYAxis { yearAxis }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel().foregroundStyle(StrandPalette.textTertiary).font(StrandFont.footnote)
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    let plot = proxy.plotRectCompat(in: geo)
                    if let last = points.last, let x = proxy.position(forX: last.date), let y = proxy.position(forY: last.bodyAge) {
                        NowCapDot(color: ramp.tip).position(x: plot.minX + x, y: plot.minY + y)
                    }
                }
                .allowsHitTesting(false)
            }
            .accessibilityLabel(Text("Body Age and your age"))
        } footer: {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                ChartFooter([("Low", BodyAgeFormat.years(ages.min() ?? 0)),
                             ("Average", BodyAgeFormat.years(ages.reduce(0, +) / Double(max(1, ages.count)))),
                             ("Peak", BodyAgeFormat.years(ages.max() ?? 0))])
                legend(ramp, showsStored: false)
            }
        }
    }

    /// The key under a chart: the body-age line, the dashed age line and, during a what-if, the grey
    /// line of the stored week.
    private func legend(_ ramp: ScoreRamp, showsStored: Bool) -> some View {
        HStack(spacing: NoopMetrics.space4) {
            HStack(spacing: NoopMetrics.space1 + 2) {
                Capsule().fill(line(ramp)).frame(width: 16, height: 3)
                Text(showsStored ? String(localized: "What if") : String(localized: "Body Age"))
            }
            if showsStored {
                HStack(spacing: NoopMetrics.space1 + 2) {
                    Capsule().fill(StrandPalette.textTertiary).frame(width: 16, height: 2)
                    Text("This week")
                }
            }
            HStack(spacing: NoopMetrics.space1 + 2) {
                Line().stroke(StrandPalette.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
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
        let values = (points + stored).flatMap { [$0.age, $0.bodyAge] }
        let lo = ((values.min() ?? 0) - 2).rounded(.down), hi = ((values.max() ?? 1) + 2).rounded(.up)
        let ramp = ScoreRamp.age(AgeTone(delta: end.bodyAge - end.age))
        return ChartCard(title: "In 20 years", subtitle: outlookLine(end, whatIf: active),
                         trailing: BodyAgeFormat.years(end.bodyAge), height: 190) {
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("Year", p.year), yStart: .value("Years", lo), yEnd: .value("Years", p.bodyAge))
                        .foregroundStyle(area(ramp))
                }
                ForEach(points) { p in
                    LineMark(x: .value("Year", p.year), y: .value("Years", p.age), series: .value("Series", "age"))
                        .foregroundStyle(StrandPalette.textSecondary).lineStyle(Self.ageStroke)
                }
                ForEach(stored) { p in
                    LineMark(x: .value("Year", p.year), y: .value("Years", p.bodyAge), series: .value("Series", "stored"))
                        .foregroundStyle(StrandPalette.textTertiary).lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                ForEach(points) { p in
                    LineMark(x: .value("Year", p.year), y: .value("Years", p.bodyAge), series: .value("Series", "body"))
                        .foregroundStyle(line(ramp)).lineStyle(Self.lineStroke)
                }
            }
            .chartXScale(domain: 0...20)
            .chartYScale(domain: lo...hi)
            // The footer names the years, so the plot needs no labels of its own along the bottom.
            .chartXAxis(.hidden)
            .chartYAxis { yearAxis }
            .accessibilityLabel(Text(outlookLine(end, whatIf: active)))
        } footer: {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                ChartFooter([("Now", BodyAgeFormat.years(points[0].bodyAge)),
                             ("+10 yr", BodyAgeFormat.years(points[10].bodyAge)),
                             ("+20 yr", BodyAgeFormat.years(end.bodyAge))])
                legend(ramp, showsStored: active)
                Text("This week's gap carried forward. An illustration, not a forecast.")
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
                    InfoButton("What if", ["Each slider changes one of this week's values and prices it with the same model. Your stored Body Age stays as it is."], symbol: "slider.horizontal.3", tint: NoopVisualStyle.iconGreen)
                    Spacer()
                    // Always laid out, so the card does not jump when the first bar moves.
                    Button("Reset") { withAnimation(.easeOut(duration: 0.2)) { overrides = [:] } }
                        .buttonStyle(.plain)
                        .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.accent)
                        .opacity(changes.isEmpty ? 0 : 1).disabled(changes.isEmpty)
                        .accessibilityHidden(changes.isEmpty)
                }
                HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space3) {
                    Text(BodyAgeFormat.years(whatIfAge))
                        .font(StrandFont.number(26)).foregroundStyle(StrandPalette.textPrimary)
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
                        .foregroundStyle(LinearGradient(colors: BodyAgeFormat.ramp(key).colors, startPoint: .top, endPoint: .bottom))
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(BodyAgeFormat.label(key))
                        .font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: NoopMetrics.space2)
                    TrendChip(text: BodyAgeFormat.signedYears(change ?? 1), color: AgeTone(delta: change ?? 0).text)
                        .opacity(change == nil ? 0 : 1)
                    Text(BodyAgeFormat.value(key, value.wrappedValue))
                        .font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
                }
                PipSlider(value: value, in: bounds, step: spec.step, ramp: BodyAgeFormat.ramp(key),
                          label: BodyAgeFormat.label(key), valueText: BodyAgeFormat.value(key, value.wrappedValue))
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
                if hasAnswers, let onAnswers {
                    Button("Edit answers", action: onAnswers)
                        .buttonStyle(.plain).font(StrandFont.subhead.weight(.medium)).foregroundStyle(StrandPalette.accent)
                        .frame(minHeight: 32)
                }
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

/// The colour wash behind the hero. A custom background takes over, as on every other screen.
struct BodyAgeScene: View {
    static let height: CGFloat = 560
    let tone: AgeTone
    @ObservedObject private var backgroundStore = BackgroundImageStore.shared

    var body: some View {
        if backgroundStore.isActive { BackgroundImageBackdrop() } else { AgeAurora(tone: tone).frame(height: Self.height) }
    }
}
