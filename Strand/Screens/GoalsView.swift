import SwiftUI
import StrandDesign
import StrandAnalytics

/// The streak, this week's quests and the personal goals on one page.
struct GoalsView: View {
    var isSheet = false

    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: GoalsSnapshot?
    @State private var editing = false

    var body: some View {
        ScreenScaffold(title: nil, topBackground: AnyView(GoalsScene()), topBackgroundScrollHeight: GoalsScene.height) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if let snapshot {
                    hero(snapshot.streak)
                    if !snapshot.quests.isEmpty { quests(snapshot.quests) }
                    GoalsCard(goals: snapshot.goals) { editing = true }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isSheet {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(StrandFont.glyph(13, weight: .bold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .frame(width: 44, height: 44)
                        .dashboardGlass(in: Circle())
                }
                .buttonStyle(.plain)
                .padding(NoopMetrics.space4)
                .accessibilityLabel(Text("Close"))
            }
        }
        .task(id: repo.refreshSeq) { await load() }
        .sheet(isPresented: $editing) { GoalsSheet { await load() } }
        #if os(macOS)
        .frame(minWidth: isSheet ? 480 : nil, minHeight: isSheet ? 640 : nil)
        #endif
    }

    private func load() async { snapshot = await GoalsSnapshot.load(repo) }

    // MARK: - Streak

    private func hero(_ streak: TrainingStreak.Result) -> some View {
        VStack(spacing: NoopMetrics.space3) {
            Text("Goals")
                .font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: NoopMetrics.space3) {
                StreakFlame(streak: streak.current, size: 116, showsCount: true)
                    .padding(.top, NoopMetrics.space4 + StreakFire.reach(streak.current, size: 116) * 0.8)
                Text(streak.current == 1 ? "training day" : "training days").font(StrandFont.headline)
            }
            .foregroundStyle(StrandPalette.textPrimary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(streak.current == 1 ? "training day" : "training days"))
            .accessibilityValue(Text(verbatim: String(streak.current)))
            NoopCard {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(streak.status).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        InfoButton(title: "How the streak works", items: Self.info)
                    }
                    StreakDays(days: streak.days)
                    Divider().overlay(StrandPalette.hairline)
                    HStack {
                        Label {
                            Text(streak.freezeLeft ? "1 freeze left this week" : "Freeze used this week")
                        } icon: {
                            Image(systemName: "snowflake")
                                .foregroundStyle(streak.freezeLeft ? StrandPalette.metricCyan : StrandPalette.textTertiary)
                        }
                        Spacer(minLength: 8)
                        Text("Longest: \(streak.longest)")
                    }
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                }
            }
            .padding(.top, NoopMetrics.space5)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, isSheet ? NoopMetrics.sectionGap : 0)
    }

    private static let info: [InfoButton.Item] = [
        .init(symbol: "flame.fill", title: "Training days count up",
              text: "Every day with a workout adds one.", tint: ScoreRamp.effort.tip),
        .init(symbol: "moon.fill", title: "Rest is part of it",
              text: "The day after a workout and days with a red Charge never cost you the streak.", tint: ScoreRamp.rest.tip),
        .init(symbol: "snowflake", title: "One freeze a week",
              text: "It covers one missed day by itself and comes back every week.", tint: StrandPalette.metricCyan),
    ]

    // MARK: - Quests

    private func quests(_ quests: [WeeklyQuests.Quest]) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("This week's quests").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: 8)
                    InfoButton(title: "About quests", items: [
                        .init(symbol: "chart.line.uptrend.xyaxis", title: "One step up",
                              text: "Each target sits just above what you did in the last four weeks.",
                              tint: ScoreRamp.recovery.tip),
                        .init(symbol: "calendar", title: "New every week",
                              text: "Targets hold still while the week runs. Missing one costs nothing."),
                    ])
                }
                ForEach(quests) { quest in
                    HStack(spacing: 14) {
                        QuestRing(quest: quest).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(quest.title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text(verbatim: quest.progressText).font(StrandFont.captionNumber)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                            PipBar(value: quest.value, range: 0...quest.target, segments: quest.pips,
                                   tint: quest.ramp.tip, height: 8,
                                   gradient: Gradient(colors: Array(quest.ramp.colors.suffix(2))))
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// The ridge path behind the streak, fading into the canvas like the other heroes.
private struct GoalsScene: View {
    static let height: CGFloat = 580

    var body: some View {
        Color.clear
            .overlay(alignment: .bottom) { Image("goalsTrail").resizable().scaledToFill() }
            .overlay(AtmosphericGrainOverlay(fadesBottom: false))
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.72),
                                         .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
