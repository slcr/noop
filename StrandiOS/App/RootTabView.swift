#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics

/// iOS navigation shell. macOS uses a `NavigationSplitView` sidebar (`RootView`); on iPhone the
/// natural analogue is a `TabView` with the most-used screens as tabs and everything else under a
/// "More" list. Every screen is the same `StrandDesign`-built view the macOS app uses.
struct RootTabView: View {
    @AppStorage("noop.coachEnabled") private var coachEnabled = true
    @AppStorage("noop.bottomBarAutoHide") private var bottomBarAutoHide = false

    /// The live gym session, owned at the app root — see `LiftSessionController`.
    @EnvironmentObject private var liftSession: LiftSessionController
    // The shell uses repository actions only; its screens observe the data themselves.
    let repo: Repository
    /// External entry points must wait until the mandatory first-run gates have completed. The root owns
    /// that state; keeping it explicit here prevents this shell's window-level sheet from covering a gate.
    let homeScreenQuickActionsEnabled: Bool

    /// Cross-screen navigation requests (e.g. Live → "Manage devices"). Devices isn't a tab — it lives
    /// behind the More list — so a request presents it as a sheet, matching the quick-action screens.
    @EnvironmentObject private var router: NavRouter
    /// The scene-local receiver for actions chosen from NOOP's Home Screen icon menu.
    @EnvironmentObject private var homeScreenQuickActions: HomeScreenQuickActionSceneDelegate

    /// Which quick-action screen the centre FAB is presenting (nil = sheet closed).
    @State private var quickAction: QuickAction?
    @Binding var widgetQuickLog: QuickLogRequest
    /// Presents the Devices manager (pair / switch bands) when a screen asks the shell to open it.
    @State private var showDevices = false
    @State private var homeAssistantExportTask: Task<Void, Never>?
    /// A routed v5 pillar screen (Insights hub / Lab Book / fused record / Rhythm) presented as a sheet
    /// when a hub row deep-links to it via NavRouter. nil = closed.
    @State private var routedPillar: NavRouter.Destination?
    @State private var selectedTab: MainTab = SettingsReturn.page == nil ? .today : .more
    @State private var coachBounce = 0
    @State private var showCoach = false
    @EnvironmentObject private var coach: AICoachEngine
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moreSearch = ""
    @FocusState private var searching: Bool
    /// One `NavigationPath` per tab, indexed by tab tag. Re-tapping the already-active tab pops
    /// that tab's stack to its root (#135) by clearing its path — an animated pop that leaves the
    /// root view alive, so an at-root re-tap keeps scroll position and never re-runs `.task`
    /// (#198; the #197 resetID/`.id()` rebuild reset both). Requires the tab roots' first-hop
    /// links to push `TabRoute`/`MoreDestination` VALUES — closure-destination links bypass the path.
    @State private var tabPaths: [NavigationPath] = {
        var paths = Array(repeating: NavigationPath(), count: MainTab.allCases.count)
        // A new accent or chart style has just rebuilt this shell from inside Settings: reopen that page.
        if let page = SettingsReturn.page {
            paths[MainTab.more.rawValue].append(MoreDestination.settings)
            paths[MainTab.more.rawValue].append(page)
        }
        return paths
    }()
    /// One scroll-to-top token per tab. Bumped when the user re-taps the active tab while it's ALREADY
    /// at its root — the other half of the iOS convention #197/#198 left unserved (an at-root re-tap was
    /// a no-op). Threaded into each tab's root via `\.scrollToTopSignal`; ScreenScaffold / LiquidTodayView
    /// scroll to their top anchor when their tab's token changes.
    @State private var scrollTop: [Int] = Array(repeating: 0, count: MainTab.allCases.count)
    /// Which More-tab groups are expanded (S2). Insights + Body stay open at rest; Data + App collapse to
    /// just their header until tapped. Persisted (#860 item 2): the user's open/closed choice must SURVIVE
    /// leaving and re-entering the More tab (and relaunch), not reset to the seed every visit. Backed by an
    /// `@AppStorage` CSV string, bridged to a `Set<String>` through `MoreSectionPrefs` so the section logic
    /// below is unchanged.
    @AppStorage(MoreSectionPrefs.storageKey) private var expandedMoreSectionsCSV = MoreSectionPrefs.defaultCSV
    private var expandedMoreSections: Set<String> { MoreSectionPrefs.decode(expandedMoreSectionsCSV) }

    /// V8 liquid redesign is the default Today; the Settings toggle lets a user fall back to the classic
    /// Today if they prefer it (keyed identically to the SettingsView toggle). Default ON.
    @AppStorage("noop.liquidTodayEnabled") private var liquidTodayEnabled = true

    /// The Today tab root, honouring the liquid/classic preference.
    @ViewBuilder private var todayTabRoot: some View {
        if liquidTodayEnabled { LiquidTodayView() } else { TodayView() }
    }

    /// Native tab selection binding. SwiftUI sends taps on the already-selected item through the
    /// setter, which lets the system tab bar retain the app's refresh / pop-to-root / scroll-to-top
    /// convention without placing a custom hit-testing layer over the platform bar.
    private var nativeTabSelection: Binding<MainTab> {
        Binding(
            get: { selectedTab },
            set: { tag in
                if tag == .coach {
                    presentCoach()
                } else if tag == selectedTab {
                    reselectTab(tag)
                } else {
                    selectedTab = tag
                }
            }
        )
    }

    /// Each tab has its own hue. An accent picked in Settings applies to all of them.
    private var tabTint: Color {
        guard StrandPalette.accentChoice == .mint else { return StrandPalette.accent }
        switch selectedTab {
        case .today, .coach: return NoopVisualStyle.iconOrange
        case .trends: return NoopVisualStyle.iconBlue
        case .sleep: return NoopVisualStyle.iconViolet
        case .more: return NoopVisualStyle.iconPink
        }
    }

    private func reselectTab(_ tab: MainTab) {
        let tag = tab.rawValue
        Task { await repo.refresh() }
        if !tabPaths[tag].isEmpty {
            tabPaths[tag] = NavigationPath()
        } else {
            scrollTop[tag] += 1
        }
    }

    // Leave day swipes and text selection to their local controls.
    private var tabSwipeEnabled: Bool { selectedTab != .today && !searching }

    /// Automatic Home Assistant delivery is driven by completed local repository refreshes. It is a
    /// separate task, so network latency can never sit on the BLE offload/write path. Background wakes
    /// and post-offload pushes share the same throttled entry point in `HomeAssistantExport`.
    private func exportToHomeAssistantIfEnabled() {
        guard HomeAssistantExport.isAutoExportConfigured,
              homeAssistantExportTask == nil else { return }
        homeAssistantExportTask = Task { @MainActor in
            defer { homeAssistantExportTask = nil }
            await HomeAssistantExport.exportIfAutoEnabled(
                repository: repo,
                reason: "refresh"
            )
        }
    }

    /// The anywhere-swipe tab-switch drag (2026-07-02). Held as a property so the attachment site can
    /// enable or disable it through a `GestureMask` instead of attaching it conditionally: a conditional
    /// attachment changes view identity, and this condition toggles on every push and pop, which would
    /// rebuild the tab roots underneath it. The same class of rebuild is what #197 caused with an
    /// `.id()` reset and #198 had to undo — it lost scroll position and re-ran `.task`.
    ///
    private var tabSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { v in
                guard tabSwipeEnabled else { return }
                let dx = v.translation.width, dy = v.translation.height
                guard abs(dx) > 60, abs(dx) > abs(dy) * 1.6 else { return }
                let next = selectedTab.adjacent(forward: dx < 0)
                if next != selectedTab {
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) { selectedTab = next }
                }
            }
    }

    var body: some View {
        // The platform tab bar is intentionally left fully native. iOS 26 supplies Liquid Glass and
        // its dynamic interaction with scrolling content automatically; older supported releases use
        // the corresponding system material and safe-area behaviour from the same TabView.
        TabView(selection: nativeTabSelection) {
            tab(todayTabRoot, "Today", "house", .today)
            tab(TrendsView(), "Trends", "chart.xyaxis.line", .trends)
            if coachEnabled { coachTab }
            tab(SleepView(), "Sleep", "moon.stars", .sleep)
            moreTab(path: $tabPaths[MainTab.more.rawValue], scrollSignal: scrollTop[MainTab.more.rawValue])
                .tag(MainTab.more)
        }
        .tint(tabTint)
        .overlay {
            if floatsCoach { floatingCoach }
        }
        .fullScreenCover(isPresented: $showCoach) {
            CoachView { showCoach = false }
                .tint(StrandPalette.accent)
        }
        .onChange(of: selectedTab) { searching = false }
        .onChangeCompat(of: repo.refreshSeq) { _ in
            exportToHomeAssistantIfEnabled()
        }
        // #1841: the "Hide bar when scrolling" preference. Here the system owns the behaviour — iOS 26's
        // tab bar MINIMISES to a pill on scroll down rather than sliding away entirely, so this is the
        // platform's read of the same intent, not a copy of ours.
        .noopTabBarAutoHide(bottomBarAutoHide)
            // Tab crossfade — README §Motion: ~240ms opacity swap between tab roots, global calm
            // easing cubic-bezier(0.22,1,0.36,1).
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: selectedTab)
            // Swipe left/right anywhere to move between tabs (2026-07-02), but ONLY while the current
            // tab is at its root. Attaching this ancestor drag gesture unconditionally defeated the
            // edge-restriction of a pushed NavigationStack screen's native interactive-pop gesture —
            // any More-tab subscreen (Settings, Devices, …) became draggable/rubber-banding from
            // anywhere, not just the left edge (#519). Disabling the recognizer once a push is active,
            // rather than just gating the onEnded action, is what stops the interference: the action
            // never runs early enough, because the recognizer competes during recognition.
            //
            // The mask does that WITHOUT changing view identity. #519 attached the gesture through a
            // conditional ViewModifier, which put the two states in separate _ConditionalContent
            // branches — and since this condition toggles on every push and pop, each navigation
            // rebuilt the whole TabView subtree and could reset @State inside the tab roots (scroll
            // offsets, chart ranges, expanded sections). `including:` keeps one view type in both
            // states, so nothing is torn down.
            //
            // The mask MUST be `.subviews`, not `.none`. `.subviews` means "enable the subview
            // hierarchy's gestures, disable the added one" — exactly this requirement. `.none` disables
            // the subview hierarchy TOO, which on a pushed screen would take out scrolling, taps and the
            // interactive-pop itself: far worse than the bug being fixed.
            .simultaneousGesture(tabSwipeGesture,
                                 including: tabSwipeEnabled && tabPaths[selectedTab.rawValue].isEmpty ? .all : .subviews)
        .task {
            await repo.refresh()
            // Backup & Sync: on-launch catch-up (see RootView). Detached + utility priority so a
            // 100MB+ whole-DB ZIP never blocks startup; gated on the auto toggle (default OFF). (Must-fix #4.)
            let backupRepo = repo
            Task.detached(priority: .utility) {
                await FolderBackup.catchUpIfDue(checkpoint: { await backupRepo.checkpointForBackup() })
            }
        }
        // Quick-action sheet presents with the calm easing (~0.42s) per the README sheet spec —
        // the easing is applied where `quickAction` is set (see `presentQuickAction`), keeping the
        // animation scoped to the sheet rather than the whole shell.
        .sheet(item: $quickAction) { action in
            quickActionDestination(action)
        }
        // Live's "Manage devices" affordance (and any future cross-screen link to Devices) routes here:
        // present the Devices manager in its own nav stack, the same way the quick-action screens do.
        .sheet(isPresented: $showDevices) {
            devicesScreen
        }
        // v5 pillar deep-links (Insights hub / Lab Book / fused record / Rhythm) present as a sheet in
        // their own nav stack — the same idiom the quick-action + Devices screens use on iPhone.
        .sheet(item: $routedPillar) { dest in
            pillarScreen(dest)
        }
        // Honour a router request: Devices keeps its dedicated sheet; the v5 pillars route through the
        // shared pillar sheet. Cleared so the same tap can fire again later.
        .onChange(of: router.requestedDestination) { _, dest in
            switch dest {
            case .devices:
                showDevices = true
                router.requestedDestination = nil
            case .insightsHub, .labBook, .fusedRecord, .rhythm:
                routedPillar = dest
                router.requestedDestination = nil
            case .coach:
                // Brief notifications can outlive the Coach preference.
                if coachEnabled { presentCoach() }
                router.requestedDestination = nil
            case .trends:
                // Trends is a primary tab on iPhone (not a pillar sheet) — switch to it.
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) { selectedTab = .trends }
                router.requestedDestination = nil
            case .activeWorkout:
                // The Today active-workout indicator opens Live through the quick-action Live sheet; once
                // it's up, LiveView consumes the one-shot `presentActiveWorkout` flag and presents the
                // in-exercise screen. Calm sheet easing, matching the other quick-action presents.
                withAnimation(Self.sheetEase) { quickAction = .live }
                router.requestedDestination = nil
            case .liveSession:
                // Live Sessions is presented from Today's own Start entry (a cover, not a routed sheet),
                // so a deep-link lands on the Today tab where that entry lives.
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) { selectedTab = .today }
                router.requestedDestination = nil
            case .journal:
                // The #627 Today journal widget opens the journal through the quick-action Journal sheet
                // (JournalScreen), matching the FAB's "Log journal" action. Calm sheet easing.
                withAnimation(Self.sheetEase) { quickAction = .journal }
                router.requestedDestination = nil
            case nil:
                break
            }
        }
        // A screen's top-bar "+" routes here: open the quick-action sheet, then clear the flag.
        .onChange(of: router.quickActionsRequested) { _, req in
            if req {
                withAnimation(Self.sheetEase) { quickAction = .menu }
                router.quickActionsRequested = false
            }
        }
        // A cold-launch selection is already pending when this shell appears; a warm selection arrives
        // through the change callback. Both route through the same screens as the centre FAB.
        .onAppear {
            presentPendingHomeScreenQuickActionIfPossible()
            presentPendingWidgetQuickLogIfPossible()
        }
        .onChange(of: homeScreenQuickActions.pendingAction) { _, _ in
            presentPendingHomeScreenQuickActionIfPossible()
        }
        .onChange(of: homeScreenQuickActionsEnabled) { _, _ in
            presentPendingHomeScreenQuickActionIfPossible()
            presentPendingWidgetQuickLogIfPossible()
        }
        .onChange(of: widgetQuickLog.pending) { _, _ in
            presentPendingWidgetQuickLogIfPossible()
        }
        // The running gym session, reachable from ANY tab. It sits above the tab bar rather than
        // inside the Lift Log screen, because a workout outlives whichever screen you wandered to —
        // and because swiping the sheet away must minimise the session, not end it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if liftSession.isActive {
                LiftSessionBar()
                    .padding(.horizontal, 14)
                    // Clear the floating tab bar with the same constant every screen uses, or the
                    // session bar sits on top of the tab labels.
                    .padding(.bottom, NoopMetrics.tabBarClearance)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: liftSession.isActive)
        // A session left running by a previous launch is back before this view exists
        // (`LiftSessionController.resumeSaved`, from `StrandiOSApp.init`), as the BAR — not as a sheet
        // thrown in the user's face; they open it when they want it.
        .sheet(isPresented: $liftSession.isPresented) {
            LiftSessionView { }
        }
    }

    /// Mandatory launch gates defer an external action. Once the shell is available, an explicit Home
    /// Screen choice supersedes any ordinary shell sheet; choosing the already-open destination simply
    /// consumes the request and leaves that screen in place.
    private func presentPendingHomeScreenQuickActionIfPossible() {
        guard homeScreenQuickActionsEnabled,
              let action = homeScreenQuickActions.pendingAction else { return }

        let destination: QuickAction = switch action {
        case .liveHeartRate: .live
        case .startWorkout: .workout
        case .logJournal: .journal
        case .breathe: .breathe
        }
        homeScreenQuickActions.consume(action)
        withAnimation(Self.sheetEase) {
            showDevices = false
            routedPillar = nil
            quickAction = destination
        }
    }

    /// Widget links use the same launch gates and sheet host as icon quick actions. No entry is
    /// written here: the destination's existing controls own validation and persistence.
    private func presentPendingWidgetQuickLogIfPossible() {
        guard let destination = widgetQuickLog.take(ifAllowed: homeScreenQuickActionsEnabled) else { return }
        let action: QuickAction = switch destination {
        case .hydration: .hydration
        case .caffeine: .caffeine
        case .journal: .journal
        case .workout: .workout
        }
        withAnimation(Self.sheetEase) {
            showDevices = false
            routedPillar = nil
            quickAction = action
        }
    }

    /// A routed v5 pillar screen wrapped in its own nav stack + Done button (mirrors `quickScreen`).
    @ViewBuilder
    private func pillarScreen(_ dest: NavRouter.Destination) -> some View {
        NavigationStack {
            Group {
                switch dest {
                case .insightsHub: InsightsHubView()
                case .labBook: LabBookView()
                case .fusedRecord: FusedRecordHost()
                case .rhythm: RhythmHost(onClose: { routedPillar = nil })
                case .devices: DevicesView()
                // .trends is never presented as a pillar sheet on iPhone (it's a primary tab — the
                // requestedDestination handler switches `selectedTab` instead), but the switch must stay
                // exhaustive. Fall back to Trends inside the sheet host if it ever arrives here.
                case .trends: TrendsView()
                // .activeWorkout routes through the quick-action Live sheet (handled above); this keeps the
                // switch exhaustive and falls back to Live if it ever reaches the pillar host.
                case .activeWorkout: LiveView()
                // .liveSession routes to the Today tab (handled above — its Start entry owns the cover);
                // this keeps the switch exhaustive and falls back to Today if it ever reaches the host.
                case .liveSession: LiquidTodayView()
                // .journal opens through the quick-action Journal sheet (handled above); this keeps the
                // switch exhaustive and falls back to the focused journal screen if it ever reaches here.
                case .journal: JournalScreen()
                case .coach: CoachView()
                }
            }
            // The Trends/Today fallbacks above emit TabRoute value pushes (#198), which need a
            // destination registered in THIS sheet's stack to resolve.
            .tabRouteDestinations()
            .background(StrandPalette.surfaceBase.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            // #1027: same fix as quickScreen — the pillar screens draw the full-bleed liquid sky, so a
            // transparent nav bar keeps it edge-to-edge instead of an opaque band clipping the top on scroll.
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { routedPillar = nil }
                        .foregroundStyle(StrandPalette.accent)
                }
            }
        }
    }

    /// Calm-easing curve (cubic-bezier(0.22,1,0.36,1)) at the README sheet-present duration.
    private static let sheetEase = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)

    // MARK: - Quick-action sheet

    /// Routes a chosen quick action to the existing screen, or shows the action menu itself.
    @ViewBuilder
    private func quickActionDestination(_ action: QuickAction) -> some View {
        switch action {
        case .menu:
            QuickActionSheet { picked in
                // Swap the menu for the chosen destination on the next runloop so the sheet
                // re-presents cleanly (avoids dismiss/re-present races). Calm easing on re-present.
                quickAction = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation(Self.sheetEase) { quickAction = picked }
                }
            }
            .presentationDetents([.height(410)])
            .presentationDragIndicator(.hidden)
        case .live:
            quickScreen(LiveView())
        case .workout:
            quickScreen(WorkoutsView())
        case .journal:
            quickScreen(JournalScreen())
        case .hrvReading:
            quickScreen(HRVSnapshotView())
        case .breathe:
            quickScreen(BreathingView())
        case .hydration:
            quickScreen(WidgetHydrationLogView())
        case .caffeine:
            quickScreen(ScreenScaffold(title: "Caffeine") { CaffeineLogCard() })
        }
    }

    /// Wraps a routed quick-action screen in its own nav stack so it has a title bar + the
    /// shared surface background, matching how the More-tab links present these same views.
    private func quickScreen<V: View>(_ view: V) -> some View {
        NavigationStack {
            view
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                // #1027: these screens draw a full-bleed liquid sky (ScreenScaffold topBackground) that runs
                // edge-to-edge under a transparent bar — exactly how the tab roots present it. An OPAQUE
                // surfaceBase toolbar background sat on top of that sky and, as the content scrolled up, its
                // extended status-bar band CLIPPED the sky + the in-content header ("Live Body Console").
                // Hiding the bar background lets the sky stay continuous under the floating Done button.
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { quickAction = nil }
                            .foregroundStyle(StrandPalette.accent)
                    }
                }
        }
    }

    /// The Devices manager wrapped in its own nav stack + Done button (mirrors `quickScreen`, but
    /// dismisses the dedicated `showDevices` sheet rather than the quick-action item).
    private var devicesScreen: some View {
        NavigationStack {
            DevicesView()
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                // #1027: same fix as quickScreen — Devices draws the full-bleed liquid sky, so a transparent
                // nav bar keeps it edge-to-edge instead of an opaque band clipping the top on scroll.
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showDevices = false }
                            .foregroundStyle(StrandPalette.accent)
                    }
                }
        }
    }

    /// The avatar floats over the bar only where the bar sits still at the bottom: compact width, and
    /// not while the bar collapses on scroll.
    private var floatsCoach: Bool {
        coachEnabled && horizontalSizeClass == .compact && !bottomBarAutoHide
    }

    /// Holds the middle slot in the bar. Selecting it opens the coach instead (`nativeTabSelection`).
    private var coachTab: some View {
        Color.clear
            .tabItem {
                if floatsCoach {
                    Image(uiImage: Self.emptyTabImage).accessibilityLabel("Coach")
                } else {
                    Label("Coach", icon: "sparkles")
                }
            }
            .tag(MainTab.coach)
    }

    private func presentCoach() {
        searching = false
        quickAction = nil
        showDevices = false
        routedPillar = nil
        coachBounce += 1
        Task { @MainActor in
            // Today's launcher asks for the coach while its own sheet is still closing, and UIKit drops
            // a presentation that starts then.
            for _ in 0..<20 where Self.isPresentingSheet {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            showCoach = true
        }
    }

    private static var isPresentingSheet: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .contains { $0.presentedViewController != nil }
    }

    private static let emptyTabImage = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in }

    private var floatingCoach: some View {
        // The clear layer spans the whole screen, keyboard area included, so the avatar stays on the bar.
        Color.clear
            .allowsHitTesting(false)
            .overlay(alignment: .bottom) {
                Button(action: presentCoach) {
                    TabBarCoach(animated: !showCoach, thinking: coach.sending)
                        .keyframeAnimator(initialValue: 1.0, trigger: coachBounce) { view, scale in
                            view.scaleEffect(reduceMotion ? 1 : scale)
                        } keyframes: { _ in
                            SpringKeyframe(0.9, duration: 0.1)
                            SpringKeyframe(1.1, duration: 0.16)
                            SpringKeyframe(1.0, duration: 0.3)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                // The tab underneath is the VoiceOver element.
                .accessibilityHidden(true)
                .padding(.bottom, 30)
            }
            .ignoresSafeArea()
    }

    private func tab<V: View>(_ view: V, _ title: LocalizedStringKey, _ icon: String,
                              _ tab: MainTab) -> some View {
        // Each primary tab gets its OWN NavigationStack so the in-content NavigationLinks (e.g. the Today
        // dashboard card rows) both navigate AND render opaque. An ORPHANED NavigationLink (no
        // NavigationStack ancestor) renders its whole label in a disabled/translucent state — that was
        // washing the Today cards over the hero scene and dimming their text to grey (2026-06-23).
        // The root view hides the system nav bar (each screen draws its own in-content header); pushed
        // detail screens get their own nav bar + back button. The stack is bound to the tab's path so a
        // re-tap of the active tab can pop it to the root (#135/#198); the roots' first-hop links push
        // TabRoute values, registered here ONCE per stack (a double registration double-pushes, #38).
        NavigationStack(path: $tabPaths[tab.rawValue]) {
            view
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
                .tabRouteDestinations()
        }
        // Drive this tab's root scroll-to-top on an at-root re-tap (#198 follow-up); read by ScreenScaffold
        // / LiquidTodayView inside. Only THIS tab's token changes on its reselect, so the others don't scroll.
        .environment(\.scrollToTopSignal, scrollTop[tab.rawValue])
        // The bar's per-tab tint stays on the bar.
        .tint(StrandPalette.accent)
        .tabItem { Label(title, icon: icon) }
        .tag(tab)
    }

    private func moreTab(path: Binding<NavigationPath>, scrollSignal: Int) -> some View {
        NavigationStack(path: path) {
            ScreenScaffold(title: "More", onRefresh: { await repo.refresh() }) {
                moreContent
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: path.wrappedValue.count) { _, depth in
                if depth > 0 { searching = false }
            }
            .toolbar(.hidden, for: .navigationBar)
            // The rows push MoreDestination VALUES so a re-tap of the More tab can pop them off the
            // bound path (#135/#198). Each destination keeps the per-screen wrapper the rows used to
            // apply inline (surfaceBase background, inline title bar, hidden bar background):
            // #1027 — a pushed sky-scaffold screen (Live, Workouts, Health, …) draws a full-bleed liquid
            // sky; an opaque surfaceBase nav-bar band sat over it and clipped the top on scroll. A hidden
            // bar background keeps the sky edge-to-edge. On the flat (no-sky) screens this is visually
            // identical at rest — the destination's own surfaceBase background shows through the bar.
            .navigationDestination(for: MoreDestination.self) { route in
                route.destination
                    .background(StrandPalette.surfaceBase.ignoresSafeArea())
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(.hidden, for: .navigationBar)
            }
            .navigationDestination(for: SettingsPage.self) { page in
                SettingsView(page: page)
                    .background(StrandPalette.surfaceBase.ignoresSafeArea())
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(.hidden, for: .navigationBar)
            }
        }
        // Scroll the More index to the top on an at-root re-tap (#198 follow-up); read by its ScreenScaffold.
        .environment(\.scrollToTopSignal, scrollSignal)
        // The bar's per-tab tint stays on the bar.
        .tint(StrandPalette.accent)
        .tabItem { Label("More", icon: "square.grid.2x2") }
    }

    private var moreContent: some View {
        let shortcuts: [MoreDestination] = [.live, .workouts, .bodyAge, .health]
        let groups: [(String, [MoreDestination])] = [
            ("Body", [.calendar, .liftLog, .weight, .health, .stress, .breathe, .intervals, .labBook, .rhythm]),
            ("Insights", [.explore, .insights, .compare, .insightsHub, .intelligence]),
            ("App", [.settings, .devices, .alarms, .automations, .powerSaving, .siriShortcuts, .testCentre]),
            ("Data", [.dataSources, .appleHealth, .fusedRecord, .miBand, .backupSync,
                      .shortcutsExport, .homeAssistant, .noopLimitations])
        ]
        let query = moreSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: NoopMetrics.space4) {
            HStack(spacing: NoopMetrics.space2) {
                Image(icon: "magnifyingglass").accessibilityHidden(true)
                TextField("Search", text: $moreSearch)
                    .focused($searching)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                if !moreSearch.isEmpty {
                    Button { moreSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }
                        .accessibilityLabel("Clear")
                }
            }
            .font(StrandFont.body)
            .foregroundStyle(StrandPalette.textSecondary)
            .padding(.horizontal, NoopMetrics.space4)
            .frame(minHeight: 48)
            .frostedGlass(in: Capsule())
            .softLift(in: Capsule())

            if query.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: NoopMetrics.space3)],
                          spacing: NoopMetrics.space3) {
                    ForEach(shortcuts, id: \.self) { route in
                        NavigationLink(value: route) {
                            MoreShortcut(route: route)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .dashboardGlassGroup(spacing: NoopMetrics.space2)
                ForEach(groups, id: \.0) { title, routes in
                    moreSection(title, routes: routes.filter { !shortcuts.contains($0) })
                }
            } else {
                let matches = MoreDestination.allCases.filter {
                    ($0 != .coach || coachEnabled) && $0.item.title.localizedStandardContains(query)
                }
                if matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    moreRows(matches)
                }
            }
        }
    }

    private func moreSection(_ title: String, routes: [MoreDestination]) -> some View {
        let isOpen = expandedMoreSections.contains(title)
        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    var open = expandedMoreSections
                    if isOpen { open.remove(title) } else { open.insert(title) }
                    expandedMoreSectionsCSV = MoreSectionPrefs.encode(open)
                }
            } label: {
                HStack {
                    Text(LocalizedStringKey(title)).font(StrandFont.headline)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(StrandFont.caption.weight(.bold))
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(isOpen ? String(localized: "Expanded") : String(localized: "Collapsed")))
            if isOpen { moreRows(routes) }
        }
    }

    private func moreRows(_ routes: [MoreDestination]) -> some View {
        NoopCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(routes, id: \.self) { route in
                    MoreRow(route: route)
                    if route != routes.last { Divider().padding(.leading, 62) }
                }
            }
        }
    }
}

/// Keep the fast-changing live value scoped to its own shortcut.
/// The coach on the tab bar, looking the way today's Charge feels. Its own view, so a data refresh redraws
/// the avatar and not the whole shell.
private struct TabBarCoach: View {
    let animated: Bool
    let thinking: Bool
    @EnvironmentObject private var repo: Repository

    var body: some View {
        CoachAvatar(size: 58, animated: animated, thinking: thinking, mood: mood)
    }

    private var mood: CoachMood {
        guard let charge = repo.today?.recovery else { return .steady }
        switch RecoveryScorer.band(charge) {
        case "red": return .tired
        case "green": return .rested
        default: return .steady
        }
    }
}

private struct MoreShortcut: View {
    let route: MoreDestination

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(icon: route.item.icon)
                    .font(StrandFont.glyph(26, weight: .semibold))
                    .foregroundStyle(route.tint)
                    .frame(width: 40, height: 40)
                    // Echo rings hang on the icon, so they stay centred on it whatever its size.
                    .background {
                        ForEach([50, 62], id: \.self) { diameter in
                            Circle().stroke(route.tint.opacity(0.13), lineWidth: 1)
                                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                        }
                    }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(StrandFont.glyph(13, weight: .semibold))
                    .foregroundStyle(NoopVisualStyle.secondaryText)
            }
            .accessibilityHidden(true)
            Text(route.item.title).font(StrandFont.headline)
                .foregroundStyle(NoopVisualStyle.primaryText)
                .padding(.top, 6)
            detail
                .font(StrandFont.footnote)
                .foregroundStyle(NoopVisualStyle.secondaryText)
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.82)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Frosted Liquid Glass tile (as before the 2026-12 redesign) with a faint tint wash inside the glass,
        // so the four shortcuts stay distinguishable at a glance.
        .background {
            route.tint.opacity(0.06)
            .mask(LinearGradient(colors: [.white, .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: NoopVisualStyle.cardRadius, style: .continuous))
        }
        .frostedGlass(in: RoundedRectangle(cornerRadius: NoopVisualStyle.cardRadius, style: .continuous))
        .softLift(in: RoundedRectangle(cornerRadius: NoopVisualStyle.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var detail: some View {
        switch route {
        case .live: MoreLiveStatus()
        case .workouts: MoreWorkoutStatus()
        case .bodyAge: MoreBodyAgeStatus()
        case .health:
            MonitorReadings { readings in
                let checked = readings.filter { $0.comparison != nil }
                let flagged = checked.filter(\.isRangeException).count
                if checked.isEmpty {
                    Text("Vital Signs")
                } else if flagged > 0 {
                    Text("\(flagged) outside range")
                } else {
                    Text("\(checked.count) in range")
                }
            }
        default: EmptyView()
        }
    }
}

private struct MoreLiveStatus: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    var body: some View {
        if live.connected, let bpm = model.bpm, bpm > 0 {
            Text("\(bpm) bpm")
        } else if live.connected {
            Text("Connected")
        } else {
            Text("Offline")
        }
    }
}

private struct MoreWorkoutStatus: View {
    @EnvironmentObject private var repo: Repository
    @State private var count: Int?

    var body: some View {
        Group {
            if let count { Text("\(count) in 7 days") }
            else { Text("…") }
        }
        .task(id: repo.refreshSeq) {
            let rows = await repo.workoutRows(days: 7)
            guard !Task.isCancelled else { return }
            let now = Int(Date().timeIntervalSince1970)
            count = rows.filter { $0.startTs <= now && $0.startTs >= now - 7 * 86400 }.count
        }
    }
}

private struct MoreBodyAgeStatus: View {
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var profile: ProfileStore
    @State private var snapshot: BodyAgeSnapshot?
    @State private var loaded = false

    var body: some View {
        Group {
            if profile.age <= 0 {
                Text("Add your date of birth")
            } else if let snapshot {
                Text("\(BodyAgeFormat.years(snapshot.bodyAge)) years")
            } else {
                Text(loaded ? "No data yet" : "…")
            }
        }
        .task(id: repo.refreshSeq) {
            let latest = await BodyAgeSnapshot.load(repo)
            guard !Task.isCancelled else { return }
            snapshot = latest
            loaded = true
        }
    }
}

/// Every screen the More index links to, as a `Hashable` value the tab's `NavigationPath` can carry
/// (#198): a closure-destination push would bypass the path and be un-poppable on tab re-tap. The
/// per-screen chrome the old inline links applied lives at the single `navigationDestination(for:)`
/// registration in `moreTab`.
private enum MoreDestination: Hashable, CaseIterable {
    case insightsHub, intelligence, coach, insights, explore, compare
    case calendar, live, workouts, liftLog, weight, bodyAge, health, labBook, stress, breathe, intervals, rhythm
    case fusedRecord, appleHealth, miBand, dataSources, backupSync, shortcutsExport, homeAssistant, noopLimitations
    case alarms, automations, testCentre, siriShortcuts, powerSaving, settings, devices

    var tint: Color {
        switch self {
        case .live, .appleHealth: NoopVisualStyle.iconRed
        case .health: NoopVisualStyle.mint
        case .workouts, .liftLog, .intervals, .miBand, .automations: NoopVisualStyle.iconOrange
        case .alarms, .bodyAge: NoopVisualStyle.iconViolet
        case .fusedRecord, .shortcutsExport, .powerSaving: NoopVisualStyle.iconGreen
        case .breathe, .homeAssistant, .devices, .dataSources: NoopVisualStyle.iconCyan
        case .explore, .labBook, .backupSync, .settings, .weight, .calendar: NoopVisualStyle.iconBlue
        case .coach, .intelligence, .insightsHub, .rhythm, .testCentre: NoopVisualStyle.iconViolet
        case .stress, .insights, .compare, .siriShortcuts, .noopLimitations: NoopVisualStyle.iconPink
        }
    }

    var item: (title: String, icon: String) {
        switch self {
        case .insightsHub: (String(localized: "What Moves You"), "wand.and.sparkles")
        case .intelligence: (String(localized: "Intelligence"), "brain.head.profile")
        case .insights: (String(localized: "Insights"), "lightbulb.fill")
        case .explore: (String(localized: "Explore"), "safari")
        case .compare: (String(localized: "Compare"), "rectangle.split.2x1.fill")
        case .live: (String(localized: "Live"), "waveform.path.ecg")
        case .workouts: (String(localized: "Workouts"), "figure.run")
        case .liftLog: (String(localized: "Lift Log"), "dumbbell.fill")
        case .bodyAge: (String(localized: "Body Age"), "hourglass")
        case .health: (String(localized: "Health"), "heart.text.square.fill")
        case .calendar: (String(localized: "Calendar"), "calendar")
        case .weight: (String(localized: "Weight"), "scalemass.fill")
        case .labBook: (String(localized: "Lab Book"), "books.vertical.fill")
        case .stress: (String(localized: "Stress"), "bolt.heart.fill")
        case .breathe: (String(localized: "Breathe"), "wind")
        case .intervals: (String(localized: "Intervals"), "timer")
        case .rhythm: (String(localized: "Rhythm"), "waveform.path")
        case .fusedRecord: (String(localized: "Your Data, Fused"), "square.stack.3d.up.fill")
        case .appleHealth: (String(localized: "Apple Health"), "heart.fill")
        case .miBand: (String(localized: "Mi Band"), "figure.walk.motion")
        case .dataSources: (String(localized: "Data Sources"), "externaldrive.fill")
        case .backupSync: (String(localized: "Backup & Sync"), "externaldrive.fill.badge.icloud")
        case .shortcutsExport: (String(localized: "Shortcuts Export"), "square.and.arrow.up.fill")
        case .homeAssistant: (String(localized: "Home Assistant"), "house.fill")
        case .noopLimitations: (String(localized: "NOOP Limitations"), "list.bullet.rectangle")
        case .alarms: (String(localized: "Alarms"), "alarm.fill")
        case .automations: (String(localized: "Automations"), "wand.and.stars")
        case .testCentre: (String(localized: "Test Centre"), "stethoscope")
        case .siriShortcuts: (String(localized: "Siri & Shortcuts"), "mic.fill")
        case .powerSaving: (String(localized: "Power saving"), "battery.25")
        case .devices: (String(localized: "Devices"), "badge.plus.radiowaves.right")
        case .settings: (String(localized: "Settings"), "gearshape.fill")
        case .coach: (String(localized: "Coach"), "sparkles")
        }
    }

    @ViewBuilder var destination: some View {
        switch self {
        case .insightsHub:     InsightsHubView()
        case .intelligence:    IntelligenceView()
        // `MoreRow` opens Coach full screen instead of pushing it; this keeps the switch exhaustive.
        case .coach:           CoachView()
        case .insights:        InsightsView()
        case .explore:         MetricExplorerView()
        case .compare:         CompareView()
        case .live:            LiveView()
        case .workouts:        WorkoutsView()
        case .liftLog:         LiftLogView()
        case .calendar:        CalendarView()
        case .weight:          WeightView()
        case .bodyAge:         BodyAgeView()
        case .health:          HealthView()
        case .labBook:         LabBookView()
        case .stress:          StressView()
        case .breathe:         BreathingView()
        case .intervals:       IntervalTimerView()
        case .rhythm:          RhythmHost()
        case .fusedRecord:     FusedRecordHost()
        case .appleHealth:     AppleHealthView()
        case .miBand:          XiaomiBandView()
        case .dataSources:     DataSourcesView()
        case .noopLimitations: NoopLimitationsView()
        case .backupSync:      BackupSyncView()
        case .shortcutsExport: ShortcutExportSettingsView()
        case .homeAssistant:  HomeAssistantSettingsView()
        case .alarms:          SmartAlarmView()
        case .automations:     AutomationsView()
        case .testCentre:      TestCentreView()
        case .siriShortcuts:   SiriShortcutsSettingsView()
        case .powerSaving:     PowerSavingView()
        case .devices:         DevicesView()
        case .settings:        SettingsView()
        }
    }
}


/// One tappable destination row in the More index. A `NavigationLink` whose label is the standard app row:
/// the SF Symbol icon in its destination tint, the title in the body text colour, a `Spacer`, and a
/// trailing `chevron.right` in `textTertiary`. ~44pt min height + the card's row insets keep the whole row a
/// comfortable tap target.
private struct MoreRow: View {
    let route: MoreDestination
    @EnvironmentObject private var router: NavRouter

    var body: some View {
        Group {
            if route == .coach {
                Button(action: router.openCoach) { label }
            } else {
                NavigationLink(value: route) { label }
            }
        }
        .buttonStyle(.plain)
    }

    private var label: some View {
        HStack(spacing: 14) {
            // Pin the icon colour explicitly. A plain inherited tint gets re-resolved by iOS to
            // its default blue a beat after first render — so the icons flashed green→blue (#184). The
            // explicit foregroundStyle on the image overrides that; the title keeps the primary colour.
            Image(icon: route.item.icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(route.tint)
                .frame(width: NoopMetrics.rowIconWidth, height: NoopMetrics.rowIconWidth)
            Text(route.item.title)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - Quick actions (centre FAB)

/// The destinations the centre FAB can present. `.menu` is the action sheet itself; the rest
/// route to existing screens. `Identifiable` so it drives `.sheet(item:)`.
private enum QuickAction: Int, Identifiable {
    case menu, live, hrvReading, workout, journal, breathe, hydration, caffeine
    var id: Int { rawValue }
}

/// The bottom sheet of quick actions presented by the centre FAB. Spec bottom sheet: surfaceOverlay
/// fill, gold hairline top edge, grab handle, three flat action rows that route to existing screens.
private struct QuickActionSheet: View {
    /// Called with the picked destination (the host swaps the menu for that screen).
    let onPick: (QuickAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Grab handle (36×4) in the slate hairline tone.
            Capsule()
                .fill(StrandPalette.hairlineStrong)
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 14)

            Text("QUICK ACTIONS")
                .font(StrandFont.overline)
                .tracking(1.6)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

            VStack(spacing: 8) {
                row("Live HR", icon: "waveform.path.ecg", tint: NoopVisualStyle.iconRed) { onPick(.live) }
                row("HRV reading", icon: "heart.text.square", tint: NoopVisualStyle.iconViolet) { onPick(.hrvReading) }
                row("Start workout", icon: "figure.run", tint: NoopVisualStyle.iconOrange) { onPick(.workout) }
                row("Log journal", icon: "square.and.pencil", tint: NoopVisualStyle.iconBlue) { onPick(.journal) }
                row("Breathe", icon: "wind", tint: NoopVisualStyle.iconCyan) { onPick(.breathe) }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            NoopChromeSurface()
                .overlay(alignment: .top) {
                    // Gold hairline top edge per the bottom-sheet spec.
                    Rectangle()
                        .fill(StrandPalette.accent.opacity(0.35))
                        .frame(height: 1)
                }
                .ignoresSafeArea()
        )
    }

    /// One flat action row: hued line icon and title.
    private func row(_ title: LocalizedStringKey, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(icon: icon)
                    .font(StrandFont.glyph(20, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: NoopMetrics.rowIconWidth, height: 38)
                Text(title)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(NoopPanelSurface(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#endif

/// #1841: apply the iOS 26 tab-bar minimise behaviour, doing nothing on older systems.
///
/// The availability branch is deliberately the ONLY branch. `RootTabView` already documents what happens
/// when a condition that flips at runtime wraps this `TabView`: #519 put two states in separate
/// `_ConditionalContent` branches, and every navigation rebuilt the whole subtree, resetting `@State`
/// inside the tab roots — scroll offsets, chart ranges, expanded sections.
///
/// So the preference must NOT select between branches. It selects the modifier's ARGUMENT, while the
/// availability check — fixed for the life of the process — is what picks a branch. Toggling the setting
/// changes a value, never the view's identity.
extension View {
    @ViewBuilder
    func noopTabBarAutoHide(_ enabled: Bool) -> some View {
        if #available(iOS 26.0, *) {
            // `.onScrollDown` minimises to a pill on downward scroll; `.never` pins it fully visible.
            self.tabBarMinimizeBehavior(enabled ? .onScrollDown : .never)
        } else {
            self
        }
    }
}
