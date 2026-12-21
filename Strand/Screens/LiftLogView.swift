import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// The Lift Log: build a program once, then run it in the gym by tapping through it.
//
// This screen is the front door — it lists the saved programs and (from a later phase) the sessions
// run from them. It lives in the Effort colour world, like Workouts, because a finished session
// lands in the `workout` table beside every other workout.
//
// EFFORT IS NEVER MODIFIED HERE (load-bearing). NOOP's Effort is computed from heart rate alone
// (Karvonen %HRR → Edwards TRIMP, `StrainScorer`), and there is no validated public path from typed
// sets/reps/weight to a cardiovascular-strain equivalent — WHOOP's own muscular load runs
// velocity-based algorithms over strap accelerometer/gyroscope data under an unpublished model.
// So the lifting figures are shown BESIDE Effort and never folded into it, matching the choice the
// imported-lifting path already made (`strain: nil, // never a fabricated cardiovascular strain`).

struct LiftLogView: View {
    @EnvironmentObject var repo: Repository

    /// Saved programs, most-recently-touched first. Loaded off the store on appear/refresh.
    @State private var programs: [LiftProgramRow] = []
    @State private var loaded = false

    /// The program being created or edited (nil = the editor is closed).
    @State private var editing: ProgramEditTarget?
    @State private var importing = false
    @State private var planning = false
    @State private var browsing = false
    /// Each planned program's exercises, for the "today" card.
    @State private var plannedItems: [String: [LiftProgramItemRow]] = [:]
    /// The live session, owned at the app root so it survives this screen going away.
    @EnvironmentObject private var session: LiftSessionController
    /// Recent finished sessions, newest first.
    @State private var history: [LiftSessionRow] = []
    /// This week's fractional sets per muscle.
    @State private var weekCounts: [LiftMuscle: Double] = [:]
    /// The session whose detail sheet is open.
    @State private var viewing: SessionDetailTarget?

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    var body: some View {
        ScreenScaffold(
            title: "Lift Log",
            onRefresh: { await load() },
            topBackground: liquidScaffoldSky()
        ) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                todaySection
                programsSection
                weekSection
                historySection
                Text("Lifting adds volume and set counts. It never changes your Effort, which stays measured from heart rate.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        // Also on a saved session: the session sheet lives above this screen and cannot tell it
        // directly, and a save does not always bump `refreshSeq`.
        .task(id: "\(repo.refreshSeq)-\(session.savedSessions)") { await load() }
        .sheet(item: $editing) { target in
            LiftProgramEditorSheet(program: target.program) {
                await load()
            }
        }
        .sheet(isPresented: $planning) {
            WorkoutPlanSheet { await load() }
        }
        .sheet(isPresented: $browsing) { ExerciseLibrarySheet() }
        .sheet(isPresented: $importing) {
            LiftProgramImportSheet { await load() }
        }
        .sheet(item: $viewing) { target in
            LiftSessionDetailSheet(session: target.session) { await load() }
        }
    }

    // MARK: - Planned today

    @ViewBuilder
    private var todaySection: some View {
        let today = programs.filter { $0.isPlanned(onWeekday: PlanWeekdays.today()) }
        if !today.isEmpty {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                SectionHeader("Planned today", overline: "Workout plan")
                ForEach(today, id: \.id) { todayCard($0) }
            }
        }
    }

    private func todayCard(_ program: LiftProgramRow) -> some View {
        let items = plannedItems[program.id] ?? []
        let done = history.contains {
            $0.programId == program.id
                && Calendar.current.isDateInToday(Date(timeIntervalSince1970: TimeInterval($0.startTs)))
        }
        return NoopCard {
            VStack(alignment: .leading, spacing: 14) {
                NavigationLink {
                    LiftProgramDetailView(programId: program.id)
                        .background(StrandPalette.surfaceBase.ignoresSafeArea())
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(program.name)
                                    .font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
                                Text("\(items.count) exercises · about \(WorkoutPlanner.estimatedMinutes(items)) min")
                                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(StrandFont.glyph(12, weight: .semibold))
                                .foregroundStyle(StrandPalette.textTertiary)
                                .accessibilityHidden(true)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(items, id: \.id) { ExerciseThumbnail(name: $0.exercise, size: 64) }
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if done {
                    Label("Done today", systemImage: "checkmark.circle.fill")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.statusPositive)
                } else {
                    Button { Task { await session.start(program: program, repo: repo) } } label: {
                        Label(session.isActive ? "Running" : "Start", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.noopPrimary)
                }
            }
        }
    }

    // MARK: - Programs

    private var programsSection: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Programs", overline: "Saved")

            if !loaded {
                ComingSoon(what: "Reading your programs…", symbol: "dumbbell")
            } else if programs.isEmpty {
                emptyState
            } else {
                NoopCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(programs.enumerated()), id: \.element.id) { idx, program in
                            programRow(program)
                            if idx < programs.count - 1 {
                                Divider().overlay(StrandPalette.hairline)
                                    .padding(.leading, NoopMetrics.cardPadding)
                            }
                        }
                    }
                }
            }

            Button { planning = true } label: {
                Label("Create a workout plan", systemImage: "calendar.badge.plus")
            }
            .buttonStyle(NoopButtonStyle(programs.isEmpty ? .primary : .secondary, fullWidth: true))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopMetrics.rowSpacing) {
                    newProgramButton(fullWidth: true).fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                    importProgramButton(fullWidth: false).fixedSize(horizontal: true, vertical: false)
                }
                VStack(spacing: NoopMetrics.rowSpacing) {
                    newProgramButton(fullWidth: true)
                    importProgramButton(fullWidth: true)
                }
            }

            Button { browsing = true } label: {
                Label("Browse exercises", systemImage: "figure.strengthtraining.traditional")
            }
            .buttonStyle(NoopButtonStyle(.secondary, fullWidth: true))
        }
    }

    private func newProgramButton(fullWidth: Bool) -> some View {
        Button {
            editing = ProgramEditTarget(id: "new", program: nil)
        } label: {
            Label("New program", systemImage: "plus")
        }
        .buttonStyle(NoopButtonStyle(.secondary, fullWidth: fullWidth))
    }

    // Filling a dozen exercise lines by hand on a phone is the most tedious thing in the
    // feature; a spreadsheet on a computer does it in a couple of minutes.
    private func importProgramButton(fullWidth: Bool) -> some View {
        Button {
            importing = true
        } label: {
            Label("Import", icon: "tray.and.arrow.down")
        }
        .buttonStyle(NoopButtonStyle(.secondary, fullWidth: fullWidth))
    }

    private var emptyState: some View {
        DataPendingNote(
            title: "No programs yet",
            message: "A program is a name and an ordered list of exercises with your targets — working sets, reps, weight, rest and your own technique note.",
            symbol: "dumbbell.fill"
        )
    }

    private func programRow(_ program: LiftProgramRow) -> some View {
        HStack(spacing: NoopMetrics.gap) {
            // A pushed page (see `LiftProgramDetailView`): it starts the session, which the root presents.
            NavigationLink {
                LiftProgramDetailView(programId: program.id)
                    .background(StrandPalette.surfaceBase.ignoresSafeArea())
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(program.name)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    if let note = program.note, !note.isEmpty {
                        Text(note)
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .lineLimit(2)
                    }
                    if let days = PlanWeekdays.summary(program.weekdayMask) {
                        Label(days, systemImage: "calendar")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.effortColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(session.isActive ? "Running" : "Start") { Task { await session.start(program: program, repo: repo) } }
                .buttonStyle(.noopPrimary)
                .frame(maxWidth: 104)
                .accessibilityLabel("Start this program")
        }
        .padding(.horizontal, NoopMetrics.cardPadding)
        .padding(.vertical, 14)
    }

    // MARK: - This week, per muscle

    private var weekSection: some View {
        let ordered = LiftMuscle.ordered.filter { (weekCounts[$0] ?? 0) > 0 }
        return VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Sets per muscle", overline: "Last 7 days · estimated")
            if ordered.isEmpty {
                NoopCard {
                    Text("Once you've logged a session, this shows how many sets each muscle got this week, against what the research associates with growth.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.rowSpacing) {
                        ForEach(ordered, id: \.self) { muscle in
                            muscleBar(muscle, sets: weekCounts[muscle] ?? 0)
                        }
                        // The band is named and sourced, never phrased as a target NOOP sets for
                        // anyone: this is not a medical device and does not prescribe.
                        DisclosureGroup("About") {
                            Text("Counted from the muscles you assigned each exercise: direct sets count once, indirect ones half. The tick is about 4 sets a week — below that, studies across GROUPS of people stop reliably detecting growth. It is a research reference, not a target for you, and above it gains continue with strongly diminishing returns and no clear ceiling, so the bar has no \"full\".")
                                .font(StrandFont.footnote)
                                .foregroundStyle(StrandPalette.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6)
                        }
                        .font(StrandFont.footnote.weight(.medium))
                        .foregroundStyle(StrandPalette.textSecondary)
                        .tint(StrandPalette.textSecondary)
                        .padding(.top, 4)
                    }
                }
            }
        }
    }

    /// The span the weekly bar is drawn across.
    ///
    /// A DRAWING choice, not a dose. The evidence puts a floor at about 4 sets a week and identifies
    /// NO ceiling for hypertrophy — gains continue above it with strongly diminishing returns — so
    /// any bar maximum is arbitrary and must never be read as a target. 20 is chosen only because it
    /// comfortably contains the range people actually train in, which puts the floor tick early on
    /// the bar and makes a normal week read as progress rather than as "finished".
    ///
    /// The NUMBER beside the bar is the truth. The bar is context for it, and a count past 20 fills
    /// the bar while the number keeps counting.
    private static let weeklySetsBarSpan = 20.0

    /// One muscle's week: the count, and where it sits relative to the evidence.
    ///
    /// This used to scale the bar 0...4 and turn it FULL and GREEN at four sets — so the screen said
    /// "done" at the exact point the research says growth merely becomes *detectable*. It was telling
    /// the user to stop at the starting line, and it contradicted the caption printed directly below
    /// it. Now four sets is a TICK a fifth of the way along, and nothing on the bar ever reads as
    /// complete, because nothing about the dose is.
    private func muscleBar(_ muscle: LiftMuscle, sets: Double) -> some View {
        let floor = LiftMetrics.ReferenceDose.hypertrophyMinimumSetsPerWeek
        let atOrAboveFloor = sets >= floor
        let fill = min(1.0, sets / Self.weeklySetsBarSpan)
        let tick = min(1.0, floor / Self.weeklySetsBarSpan)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(muscle.displayName)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
                Spacer(minLength: 0)
                // Deliberately NOT a success colour. There is no success point to signal, and a
                // green number is exactly what made four sets read as an achievement.
                Text(LiftFormat.trim(sets))
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(StrandPalette.textPrimary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(NoopVisualStyle.inset)
                    Capsule()
                        // Muted below the floor — below it growth is not reliably detectable, which
                        // is worth showing — and the ordinary accent above it. Never a "done" colour.
                        .fill(StrandPalette.effortColor.opacity(atOrAboveFloor ? 1.0 : 0.45))
                        .frame(width: max(2, geo.size.width * fill))
                    // The floor, marked where it actually falls.
                    Capsule()
                        .fill(StrandPalette.textPrimary.opacity(0.45))
                        .frame(width: 2)
                        .offset(x: max(0, geo.size.width * tick - 1))
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 6)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(atOrAboveFloor
                                ? String(localized: "\(muscle.displayName): \(LiftFormat.trim(sets)) sets, at or above the weekly floor of \(LiftFormat.trim(floor))")
                                : String(localized: "\(muscle.displayName): \(LiftFormat.trim(sets)) sets, below the weekly floor of \(LiftFormat.trim(floor))"))
        }
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Sessions", overline: "Recent")
            if history.isEmpty {
                NoopCard {
                    Text("Finished sessions land here, with every set you logged.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            } else {
                NoopCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(history.enumerated()), id: \.element.id) { idx, session in
                            Button {
                                viewing = SessionDetailTarget(id: session.id, session: session)
                            } label: {
                                historyRow(session)
                            }
                            .buttonStyle(.plain)
                            if idx < history.count - 1 {
                                Divider().overlay(StrandPalette.hairline)
                                    .padding(.leading, NoopMetrics.cardPadding)
                            }
                        }
                    }
                }
            }
        }
    }

    private func historyRow(_ session: LiftSessionRow) -> some View {
        HStack(spacing: NoopMetrics.gap) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.programName ?? String(localized: "Session"))
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(Date(timeIntervalSince1970: TimeInterval(session.startTs))
                        .formatted(date: .abbreviated, time: .shortened))
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(StrandFont.glyph(12, weight: .semibold))
                .foregroundStyle(StrandPalette.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, NoopMetrics.cardPadding)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    // MARK: - Load

    private func load() async {
        guard let store = await repo.storeHandle() else { return }
        programs = (try? await store.liftPrograms(deviceId: repo.deviceId)) ?? []

        let now = Int(Date().timeIntervalSince1970)
        history = ((try? await store.liftSessions(deviceId: repo.deviceId,
                                                  fromTs: now - 180 * 86_400,
                                                  toTs: now)) ?? [])
            .filter { $0.endTs != nil }                 // an abandoned session is not history
            .sorted { $0.startTs > $1.startTs }
        weekCounts = (try? await store.liftSetCounts(deviceId: repo.deviceId,
                                                      fromTs: now - 7 * 86_400,
                                                      toTs: now).fractional) ?? [:]
        var planned: [String: [LiftProgramItemRow]] = [:]
        for program in programs where program.isPlanned(onWeekday: PlanWeekdays.today()) {
            planned[program.id] = (try? await store.liftProgramItems(programId: program.id)) ?? []
        }
        plannedItems = planned
        loaded = true
    }
}

/// The session whose detail is being read back. A wrapper rather than a retroactive `Identifiable`
/// on `LiftSessionRow`, keeping the store's row types free of app-layer conformances.
private struct SessionDetailTarget: Identifiable {
    let id: String
    let session: LiftSessionRow
}


/// Identifies what the editor sheet is editing. A wrapper rather than a retroactive `Identifiable`
/// on `LiftProgramRow`, so the store's row types stay free of app-layer conformances — and so
/// "new program" has an identity of its own to present on.
private struct ProgramEditTarget: Identifiable {
    let id: String
    let program: LiftProgramRow?
}
