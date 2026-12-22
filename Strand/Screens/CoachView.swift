import SwiftUI
import MarkdownUI
import StrandDesign
import StrandAnalytics

/// Coach, the one feature in NOOP that talks to the network.
///
/// It is strictly opt-in and bring-your-own-key: the user pastes their own OpenAI
/// or Anthropic API key (stored in the macOS Keychain by `AICoachEngine`), and only
/// a compact text summary of their metrics plus their question ever leaves the Mac.
/// Nothing is sent until a key is saved and a question asked, or, with data consent, a page writes its daily note.
///
/// This screen compiles against `AICoachEngine`'s public API (the macos-core agent's
/// contract): `hasKey`, `provider` / `provider.modelOptions`, `model`, `messages`,
/// `sending`, `errorText`, `setKey(_:)`, `clearKey()`, and `send(_:)`.
struct CoachView: View {
    /// Set when the screen covers the app, which then needs its own way out.
    var onClose: (() -> Void)?

    @EnvironmentObject var coach: AICoachEngine
    /// K8: used by "Save to Journal" — saves the coach advice as a journal entry with the text
    /// in the notes field, so it appears alongside other journal entries in Insights.
    @EnvironmentObject var repo: Repository

    /// Draft text in the composer (the question being typed).
    /// K15: the composer draft is persisted to UserDefaults so it survives an app relaunch.
    /// Restored on first appear, saved on every change.
    private static let draftKey = "coach.composerDraft"
    @State private var draft: String = UserDefaults.standard.string(forKey: "coach.composerDraft") ?? ""
    /// Pending key text in the setup card (never persisted here, handed to `setKey`).
    @State private var keyDraft: String = ""
    /// The replacement key, typed into the editor a rejection or Update key opens. Separate from
    /// `keyDraft` so the
    /// setup card's own field is untouched, and cleared on save so a secret does not sit in view state
    /// after it has been stored.
    @State private var keyFix: String = ""
    @State private var showKeyEditor = false
    /// Whether the model selector is in free-text "Custom…" mode.
    @State private var customModel: Bool = false
    /// The id typed in the "Custom…" field.
    @State private var customModelDraft: String = ""
    @FocusState private var composerFocused: Bool

    /// K2: confirmation gate for the destructive "Clear conversation" toolbar action.
    @State private var showClearConfirm = false
    /// #2243: the coach settings, presented as a sheet. See `CoachSettingsView` for why a sheet
    /// rather than a push.
    @State private var showSettings = false
    @State private var showPersonality = false
    @State private var showHistory = false
    @AppStorage(CoachPersonality.storageKey) private var personality = CoachPersonality.standard

    // K4: on-device voice input for the composer (iOS only). macOS gets a no-op stub via
    // `#if os(iOS)` guards — the shared file keeps compiling for both targets.
    #if os(iOS)
    @StateObject private var voiceInput = CoachVoiceInput()
    /// Provider labels are long ("Custom (OpenAI-compatible)"), and there are five of them now —
    /// five segmented segments on an iPhone are unreadable. Regular width (iPad/Mac) keeps the
    /// segmented control; compact width uses a menu. Same tags, same selection.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// Contextual suggestion chips, derived from today's bands by `AICoachEngine.suggestions`
    /// (→ `CoachSuggestions`). Falls back to a stable generic set when there is no data. Recomputed
    /// on each body evaluation so a fresh sync immediately updates the chips.
    private var suggestions: [String] { coach.suggestions }

    var body: some View {
        Group {
            if coach.isConfigured { chat } else { setup }
        }
        // The composer is the only field, and a tap outside it or a drag on the page puts the keyboard
        // away. Without this the keyboard stayed up until a message was sent.
        .dismissesKeyboardOnTap($composerFocused)
        // macOS only. On iOS these actions live in `connectionMenu` instead, because this bar is hidden for
        // a primary tab root and VISIBLE in the pillar sheet, so leaving them here would render nothing
        // on the Coach tab and a duplicate of the menu in the sheet. One control per platform, reachable
        // in both of iOS's presentations. The `#if` sits on the CHAIN rather than inside the builder:
        // `ToolbarContentBuilder` is not relied on to accept an empty body, and the one other
        // conditional toolbar here (CoupledView) always yields an item. (#2206)
        #if os(macOS)
        .toolbar {
            if coach.isConfigured {
                ToolbarItem {
                    Button {
                        toggleKeyEditor()
                    } label: {
                        Label("Update key", icon: "key.fill")
                    }
                }
                // K2: wipe the persisted + in-memory conversation. Confirmed, since it's destructive.
                ToolbarItem {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label("Clear conversation", icon: "trash")
                    }
                    .help("Clear the saved conversation")
                    .accessibilityLabel("Clear conversation")
                    .disabled(coach.messages.isEmpty)
                }
                ToolbarItem {
                    Button(role: .destructive) {
                        coach.disconnect()
                        keyDraft = ""
                    } label: {
                        Label("Disconnect", icon: "gearshape")
                    }
                    .help("Forget the saved key and disconnect")
                    .accessibilityLabel("Disconnect provider")
                }
            }
        }
        #endif
        // #2243: coach settings. `repo` rides along because the scaffold's environment is not
        // inherited by a sheet's own view tree.
        .sheet(isPresented: $showSettings) {
            CoachSettingsView()
                .environmentObject(coach)
                .environmentObject(repo)
        }
        .sheet(isPresented: $showPersonality) { CoachPersonalityPicker() }
        .sheet(isPresented: $showHistory) {
            CoachHistorySheet().environmentObject(coach)
        }
        .confirmationDialog(
            "Clear conversation?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) { coach.clearConversation() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the saved conversation from this device. Coach history is your own notes, not medical advice.")
        }
        // K2 + K5 ordering matters and every step gates on an EMPTY transcript, so this is ONE `.task`
        // running sequentially (separate `.task`s can interleave at their await points on the same
        // actor): restore whatever the prior launch persisted, THEN surface a brief the scheduled
        // notification already generated (if any), THEN the interactive first-open brief — so
        // `startBriefIfNeeded` only ever runs over the network when BOTH of the above left the
        // transcript genuinely empty.
        .task {
            await coach.loadPersistedMessagesIfNeeded()
            coach.retireStaleConversationIfNeeded()
            // Gated on the transcript BEFORE consuming. `consumeStoredBrief()` clears the unconsumed
            // flag, and `surfaceScheduledBrief` then drops the text if a transcript exists, so a brief
            // that arrived on a day with a conversation already open was consumed and thrown away, gone
            // for good.
            if coach.messages.isEmpty, let stored = CoachBriefScheduler.consumeStoredBrief() {
                coach.surfaceScheduledBrief(stored)
            }
            CoachBriefScheduler.activateIfEnabled { await coach.generateBrief() }
            await coach.startBriefIfNeeded()
        }
        // #1862: a question handed over by the Today launcher sheet. Cleared BEFORE sending so a view
        // rebuild mid-flight cannot send it twice, and gated on `isConfigured` so an unconfigured handoff
        // (which the launcher does not produce, but a future caller might) degrades to showing setup
        // rather than a failed request.
        .task(id: coach.pendingPrompt) {
            guard let prompt = coach.pendingPrompt, !prompt.isEmpty else { return }
            coach.pendingPrompt = nil
            guard coach.isConfigured else { return }
            await coach.send(prompt)
        }
        // K15: persist the composer draft so it survives an app relaunch.
        .onChangeCompat(of: draft) { newValue in
            UserDefaults.standard.set(newValue, forKey: Self.draftKey)
        }
        // K14: haptic feedback when a reply arrives (sending goes true → false).
        .onChangeCompat(of: coach.sending) { isSending in
            if !isSending && !coach.messages.isEmpty {
                triggerReplyHaptic()
            }
        }
        // A consent toggle AFTER the initial load re-checks the brief (the original `.task(id:)`
        // behaviour); the guard inside `startBriefIfNeeded` (messages.isEmpty) keeps this a no-op once
        // a conversation exists.
        .onChangeCompat(of: coach.dataConsent) { _ in
            Task { await coach.startBriefIfNeeded() }
        }
    }

    // MARK: - Layout

    private var setup: some View {
        ScreenScaffold(title: "Coach",
                       subtitle: "Ask about your charge, effort, rest and workouts, grounded in your own numbers.",
                       topBackground: AnyView(backdrop),
                       trailing: { closeButton }) {
            setupCard
        }
    }

    private var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Lazy so off-screen messages aren't all laid out at once; the `maxStoredMessages` cap
                // already bounds the transcript.
                LazyVStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    if coach.messages.isEmpty && !coach.sending { greeting }
                    // A reply starts as an empty message; it shows once its first words arrive.
                    let shown = coach.messages.filter { !$0.text.isEmpty }
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, message in
                        CoachBubble(message: message,
                                    streaming: coach.sending && message.id == coach.messages.last?.id,
                                    stamped: index == 0 || message.sentAt.timeIntervalSince(shown[index - 1].sentAt) > 3600,
                                    onSave: saveAdvice)
                            .equatable().id(message.id)
                    }
                    if coach.sending {
                        CoachTypingBubble()
                            // Right under the bubbles of the reply it continues.
                            .padding(.top, coach.messages.last?.role == .assistant ? CoachBubble.gap - NoopMetrics.space3 : 0)
                            .id("typing")
                    }
                    if let error = coach.errorText, !error.isEmpty { errorBanner(error) }
                    if coach.keyRejected || showKeyEditor { keyRepairPanel }
                    // K7: follow-ups after a reply, otherwise the contextual starters.
                    if !coach.sending {
                        promptList(showFollowUpChips ? Array(AICoachEngine.followUpSuggestions.prefix(3)) : suggestions)
                    }
                    // Below a conversation it would be a wall of small print. The settings keep it.
                    if coach.messages.isEmpty && !coach.sending { CoachPrivacyNote().padding(.top, NoopMetrics.space3) }
                }
                .padding(.horizontal, NoopMetrics.space4)
                .padding(.vertical, NoopMetrics.space3)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            #if os(iOS)
            // #697 parity: no sideways rubber-band on a vertical scroll.
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .onChangeCompat(of: coach.messages.count) { _ in scrollToEnd(proxy) }
            .onChangeCompat(of: coach.sending) { _ in scrollToEnd(proxy) }
            // Each finished bubble moves the page along with the reply.
            .onChangeCompat(of: coach.sending ? CoachReply.bubbles(coach.messages.last?.text ?? "").count : 0) { count in
                if count > 1 { scrollToEnd(proxy) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { chatHeader }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: NoopMetrics.space1) {
                // K12: show a rough token estimate when the draft is non-empty.
                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let tokens = coach.estimatedTokens(forDraft: draft) {
                    tokenEstimateBar(tokens)
                }
                composer
            }
            .frame(maxWidth: 700)
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.top, NoopMetrics.space4)
            .padding(.bottom, NoopMetrics.space2)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(stops: [.init(color: StrandPalette.surfaceBase.opacity(0), location: 0),
                                       .init(color: StrandPalette.surfaceBase, location: 0.35)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
        }
        .background { chatBackground.ignoresSafeArea() }
    }

    private var chatBackground: some View {
        StrandPalette.surfaceBase.overlay(alignment: .top) { backdrop }
    }

    private var backdrop: some View {
        LinearGradient(colors: [NoopVisualStyle.iconViolet.opacity(0.26), NoopVisualStyle.iconBlue.opacity(0.08),
                                .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 360)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var chatHeader: some View {
        // Stacked rather than one row so the avatar stays centred whatever each side holds (two
        // controls on the left, one or two on the right).
        ZStack(alignment: .top) {
            HStack(alignment: .top, spacing: NoopMetrics.space2) {
                connectionMenu
                Button { showHistory = true } label: { headerGlyph("clock.arrow.circlepath") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chats")
                Spacer()
                Button { coach.newConversation() } label: { headerGlyph("square.and.pencil") }
                    .buttonStyle(.plain)
                    .disabled(coach.messages.isEmpty || coach.sending)
                    .accessibilityLabel("New chat")
                closeButton
            }
            VStack(spacing: -NoopMetrics.space2) {
                avatarButton(size: 56, thinking: coach.sending)
                Text(coach.sending ? "Coach is thinking…" : personality.name)
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, NoopMetrics.space3)
                    .frame(minHeight: 30)
                    .dashboardGlass(in: Capsule())
            }
        }
        .padding(.horizontal, NoopMetrics.space4)
        .padding(.bottom, NoopMetrics.space4)
        // The page's own background again, so messages fade out before they reach the avatar.
        .background {
            chatBackground
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)
        }
    }

    /// Tapping the coach opens its personalities.
    private func avatarButton(size: CGFloat, thinking: Bool = false) -> some View {
        Button { showPersonality = true } label: {
            CoachAvatar(size: size, animated: !showPersonality, thinking: thinking).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Personality")
    }

    @ViewBuilder private var closeButton: some View {
        if let onClose {
            Button(action: onClose) { headerGlyph("xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
        }
    }

    private func headerGlyph(_ name: String) -> some View {
        Image(icon: name)
            .font(StrandFont.headline)
            .foregroundStyle(StrandPalette.textPrimary)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .dashboardGlass(in: Circle())
    }

    // MARK: - Setup (no key yet)

    private var setupCard: some View {
        StrandCard(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    avatarButton(size: 52)
                    Text("Connect a provider")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                }

                Text("Coach uses your own API key. Pick a provider, paste a key, and choose a model. Your key is stored securely in the Keychain and never leaves \(Platform.deviceNounPhrase) except as the request you make.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                // Provider
                VStack(alignment: .leading, spacing: 6) {
                    Text("Provider").strandOverline()
                    providerPicker
                }

                // Server URL (Custom / local LLM only)
                if coach.provider == .custom {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Server URL").strandOverline()
                        TextField("http://localhost:11434/v1", text: $coach.customBaseURL)
                            .textFieldStyle(.plain)
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                            .disableAutocorrection(true)
                            .accessibilityLabel("Server URL")
                        Text("Any OpenAI-compatible server: Ollama, LM Studio, llama.cpp, or your own gateway. Stays on your network; nothing leaves \(Platform.deviceNounPhrase).")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Key header").strandOverline()
                        Picker("Key header", selection: $coach.customAuthHeader) {
                            ForEach(CustomAIAuthHeader.allCases) { header in
                                Text(header.displayName).tag(header)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .accessibilityLabel("Key header")
                        Text("Use Bearer for most local servers; use x-api-key for gateways that require the key in that header.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Model
                modelSelector

                // Key
                VStack(alignment: .leading, spacing: 6) {
                    Text(coach.provider == .custom ? "API key (optional)" : "API key").strandOverline()
                    SecureField(coach.provider == .custom
                                ? "Only if your server requires one"
                                : "Paste your \(coach.provider.displayName) API key", text: $keyDraft)
                        .textFieldStyle(.plain)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                        .onSubmit { coach.provider == .custom ? connectCustom() : saveKey() }
                        .accessibilityLabel("API key")
                }

                HStack {
                    if coach.provider == .custom {
                        NoopButton("Connect", systemImage: "link", kind: .primary, action: connectCustom)
                            .disabled(coach.customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } else {
                        NoopButton("Save key", systemImage: "key.fill", kind: .primary, action: saveKey)
                            .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Spacer()
                }

                // Whatever the last attempt from THIS card ran into. The setup card had no error line
                // at all, so every way it can fail before a key is committed failed silently: a Refresh
                // the provider turned away, a Connect to a server that wants auth. The wearer saw a
                // button do nothing. No repair affordance beside it, unlike the chat: the key field is
                // already on screen, which is the whole point of the card.
                if let error = coach.errorText, !error.isEmpty {
                    errorBanner(error)
                }

                Divider().overlay(StrandPalette.hairline)
                CoachPrivacyNote()
            }
        }
    }

    /// The provider choice. Segmented where there is room (Mac, iPad, the setup card on a wide
    /// window); a menu on a compact iPhone width, where five provider labels — one of them
    /// "Custom (OpenAI-compatible)" — turn a segmented control into unreadable slivers.
    @ViewBuilder
    private var providerPicker: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            providerPickerCore.pickerStyle(.menu)
        } else {
            providerPickerCore.pickerStyle(.segmented)
        }
        #else
        providerPickerCore.pickerStyle(.segmented)
        #endif
    }

    private var providerPickerCore: some View {
        Picker("Provider", selection: $coach.provider) {
            ForEach(AIProvider.allCases) { p in
                Text(p.displayName).tag(p)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Provider")
    }

    /// Model selector: a Picker over the model choices with a free-text "Custom…" path and a
    /// "Refresh models" button that fetches the provider's live list.
    private var modelSelector: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Model").strandOverline()
                Spacer()
                Button {
                    Task { await coach.refreshModels() }
                } label: {
                    Label("Refresh models", icon: "arrow.clockwise")
                        .font(StrandFont.footnote)
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.plain)
                .foregroundStyle(StrandPalette.accent)
                .disabled(!coach.hasKey)
                .help("Fetch the available models from \(coach.provider.displayName) using your saved key")
                .accessibilityLabel("Refresh models from provider")
            }

            Picker("Model", selection: modelPickerSelection) {
                ForEach(coach.modelChoices, id: \.self) { choice in
                    Text(choice.displayName).tag(Optional(choice))
                }
                Divider()
                Text("Custom…").tag(nil as CoachModelChoice?)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityLabel("Model")

            if coach.modelChoices.contains(where: \.fastMode) {
                Text("Fast mode uses higher OpenAI API rates.")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if customModel {
                HStack(spacing: 8) {
                    TextField("Enter a model id", text: $customModelDraft)
                        .textFieldStyle(.plain)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                        .onSubmit(applyCustomModel)
                        .accessibilityLabel("Custom model id")

                    Button("Use", action: applyCustomModel)
                        .buttonStyle(NoopButtonStyle(.secondary))
                        .disabled(customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Use custom model")
                }
            }
        }
    }

    private var modelPickerSelection: Binding<CoachModelChoice?> {
        Binding(
            get: { customModel ? nil : coach.modelChoice },
            set: { newValue in
                if let newValue {
                    customModel = false
                    coach.selectModel(newValue)
                } else {
                    customModel = true
                    if customModelDraft.isEmpty { customModelDraft = coach.model }
                }
            }
        )
    }

    private func applyCustomModel() {
        let trimmed = customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coach.selectModel(CoachModelChoice(id: trimmed))
        customModel = false
    }

    // MARK: - Connected state

    /// #2206: settings and the connection actions. They live in the screen rather than in a navigation
    /// bar because iOS hides that bar here, and Disconnect is the only route back to the setup card.
    /// macOS also keeps its toolbar.
    ///
    /// Worth knowing before changing `disconnect()`: neither `hasKey` nor `isConfigured` is published,
    /// since `hasKey` reads the Keychain on each evaluation. The setup card reappears because
    /// `disconnect()` ALSO assigns the published `messages`, which is what re-evaluates the body. A
    /// future disconnect that stopped clearing the transcript would clear the key and leave this screen
    /// showing a chat for a connection that no longer exists. macOS has depended on the same coupling
    /// since its toolbar button existed, so this is a latent edge being written down, not a new one.
    private var connectionMenu: some View {
        Menu {
            Button {
                showSettings = true
            } label: {
                Label("Coach settings", icon: "slider.horizontal.3")
            }
            Button {
                showPersonality = true
            } label: {
                Label("Personality", icon: "face.smiling")
            }
            #if os(iOS)
            Button {
                toggleKeyEditor()
            } label: {
                Label("Update key", icon: "key.fill")
            }
            Button {
                showClearConfirm = true
            } label: {
                Label("Clear conversation", icon: "trash")
            }
            .disabled(coach.messages.isEmpty)
            Button(role: .destructive) {
                coach.disconnect()
                keyDraft = ""
            } label: {
                Label("Disconnect", icon: "gearshape")
            }
            #endif
        } label: {
            headerGlyph("slider.horizontal.3")
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Coach settings")
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Text("Ask your first question")
                .font(StrandFont.title2)
                .foregroundStyle(StrandPalette.textPrimary)
            Text("Coach reads a summary of your last two weeks plus 30-day averages and recent workouts, then answers in plain language. Try a suggestion below.")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, NoopMetrics.space6)
    }

    private func errorBanner(_ message: String) -> some View {
        StrandCard(padding: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(icon: "exclamationmark.triangle.fill")
                    .foregroundStyle(StrandPalette.statusCritical)
                    .accessibilityHidden(true)
                Text(message)
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.statusCritical)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Error: \(message)")
    }

    /// The inline replacement-key editor, shown after a rejection or an Update key action.
    ///
    /// Saving goes through `setKey`, which replaces the stored key and leaves the transcript alone. The
    /// existing route was the Disconnect button, which also wipes the conversation and un-commits a
    /// custom provider: far more than correcting a typo asks for, and named for an outcome the wearer
    /// is trying to avoid.
    private var keyRepairPanel: some View {
        StrandCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if coach.keyRejected {
                    Text("Paste the corrected key. Your conversation is kept.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SecureField("Paste your \(coach.provider.displayName) API key", text: $keyFix)
                    .textFieldStyle(.plain)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                    .onSubmit(saveRepairedKey)
                    .accessibilityLabel(coach.keyRejected ? Text("Corrected API key") : Text("API key"))
                HStack {
                    NoopButton("Update key", systemImage: "key.fill", kind: .primary, action: saveRepairedKey)
                        .disabled(keyFix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    if showKeyEditor && !coach.keyRejected {
                        Button("Cancel") { toggleKeyEditor() }
                    }
                }
            }
        }
    }

    /// Store the corrected key and drop it from view state. `setKey` clears the error and the rejection
    /// flag, which is what closes this panel.
    private func saveRepairedKey() {
        let trimmed = keyFix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coach.setKey(trimmed)
        guard coach.errorText == nil else { return }
        keyFix = ""
        showKeyEditor = false
    }

    private func toggleKeyEditor() {
        showKeyEditor.toggle()
        if !showKeyEditor { keyFix = "" }
    }

    /// Ready answers on the wearer's own side of the chat. A tap sends one.
    private func promptList(_ prompts: [String]) -> some View {
        VStack(alignment: .trailing, spacing: NoopMetrics.space2) {
            ForEach(prompts, id: \.self) { prompt in
                Button {
                    send(prompt)
                } label: {
                    Text(prompt)
                        .font(StrandFont.subhead.weight(.medium))
                        .foregroundStyle(NoopVisualStyle.iconBlue)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, NoopMetrics.space4)
                        .padding(.vertical, NoopMetrics.space2)
                        .frame(minHeight: 44)
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(NoopVisualStyle.iconBlue.opacity(0.45), lineWidth: 1)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(LiquidPressStyle())
                .accessibilityLabel("Suggested prompt: \(prompt)")
            }
        }
        .padding(.leading, 48)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, NoopMetrics.space2)
    }

    /// K7: True when follow-up chips should show instead of the initial contextual chips —
    /// i.e. the transcript is non-empty, the last message is from the assistant, and a reply
    /// is not currently in flight.
    private var showFollowUpChips: Bool {
        guard let last = coach.messages.last, !coach.sending else { return false }
        return last.role == .assistant
    }

    /// K12: A subtle token estimate shown below the composer when the draft is non-empty.
    /// Uses the ~4 chars/token heuristic — an estimate only, not an exact tokenizer count.
    private func tokenEstimateBar(_ tokens: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "speedometer")
                .font(StrandFont.glyph(10))
                .foregroundStyle(StrandPalette.textTertiary)
            Text("~\(tokens) tokens")
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textTertiary)
            if tokens > 8000 {
                Text("· may exceed small context windows")
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .padding(.top, 2)
    }

    /// The floating input bar: field, microphone and Send on one piece of glass.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: NoopMetrics.space1) {
            TextField("Ask Coach about your data…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1...5)
                .focused($composerFocused)
                .padding(.leading, NoopMetrics.space3)
                .padding(.vertical, NoopMetrics.space3)
                .onSubmit { send(draft) }
                .accessibilityLabel("Question")

            // K4: on-device voice input (iOS only). macOS compiles this section out entirely.
            #if os(iOS)
            micButton
            #endif

            Button {
                send(draft)
            } label: {
                Group {
                    if coach.sending {
                        ProgressView().controlSize(.small).tint(StrandPalette.surfaceBase)
                    } else {
                        Image(systemName: "arrow.up").font(StrandFont.headline)
                    }
                }
                .frame(width: 44, height: 44)
                .foregroundStyle(StrandPalette.surfaceBase)
                .background(StrandPalette.textPrimary.opacity(canSend ? 1 : 0.35), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(NoopMetrics.space1 + 2)
        .dashboardGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var canSend: Bool {
        !coach.sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - K4: Voice input (iOS only)

    #if os(iOS)
    /// Mic button: starts/stops on-device speech recognition. Disabled when the locale lacks
    /// on-device support or permission is denied; tapping when permission is not yet determined
    /// triggers the system prompt.
    private var micButton: some View {
        Button {
            toggleVoice()
        } label: {
            Group {
                if voiceInput.isRecording {
                    Image(systemName: "stop.circle.fill")
                        .font(StrandFont.glyph(18, weight: .medium))
                        .foregroundStyle(StrandPalette.statusCritical)
                } else {
                    Image(icon: "mic.fill")
                        .font(StrandFont.glyph(15, weight: .semibold))
                        .foregroundStyle(canUseVoice ? StrandPalette.textSecondary : StrandPalette.textTertiary)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!micButtonEnabled)
        .help(voiceInput.statusMessage ?? "Ask out loud")
        .accessibilityLabel(voiceInput.isRecording ? "Stop voice input" : "Voice input")
        .accessibilityHint(voiceInput.statusMessage ?? "Transcribes your question on-device")
    }

    /// Whether the mic button is tappable: not while sending, and only if voice is either
    /// already usable or permission hasn't been asked yet (first tap triggers the prompt).
    private var canUseVoice: Bool { voiceInput.canUseVoice }
    private var micButtonEnabled: Bool {
        !coach.sending && (canUseVoice || voiceInput.authorization == .notDetermined)
    }

    private func toggleVoice() {
        if voiceInput.isRecording {
            voiceInput.stopTranscribing { finalText in
                let trimmed = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    // Append to the draft (not replace) so a user can speak into existing text.
                    draft = draft.isEmpty ? trimmed : "\(draft) \(trimmed)"
                }
            }
        } else {
            // First tap with undetermined permission triggers the system prompt; if granted,
            // start transcribing immediately on the next tap. If already authorized, start now.
            if voiceInput.authorization == .notDetermined {
                voiceInput.requestAuthorization { state in
                    if state == .authorized {
                        voiceInput.startTranscribing { partial in
                            draft = partial
                        }
                    }
                }
            } else {
                voiceInput.startTranscribing { partial in
                    draft = partial
                }
            }
        }
    }
    #endif

    // MARK: - Actions

    private func saveKey() {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coach.setKey(trimmed)
        keyDraft = ""
    }

    /// Commit the Custom (local) provider: save an optional key, then connect on the entered URL.
    private func connectCustom() {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            coach.setKey(trimmed)
            keyDraft = ""
        }
        coach.connectCustom()
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !coach.sending else { return }
        draft = ""
        composerFocused = false
        Task { await coach.send(trimmed) }
    }

    /// K14: Trigger a subtle haptic when the Coach reply arrives. On iOS, a light impact feedback.
    /// macOS doesn't have an equivalent simple API, so it's a no-op there.
    private func triggerReplyHaptic() {
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }

    /// K8: Save a coach reply to the journal as a note, so it appears alongside other journal
    /// entries in Insights and can be reviewed later. Uses the existing journal API with a
    /// fixed question ("Coach advice") and the reply text in the notes field.
    private func saveAdvice(_ text: String) {
        let day = Repository.localDayKey(Date())
        Task {
            await repo.saveJournalAnswer(
                day: day,
                question: "Coach advice",
                answeredYes: true,
                notes: text
            )
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(StrandMotion.fade) {
            if coach.sending {
                proxy.scrollTo("typing", anchor: .bottom)
            } else if let last = coach.messages.last {
                // A reply is read from its first line.
                proxy.scrollTo(last.id, anchor: last.role == .assistant ? .top : .bottom)
            }
        }
    }
}

/// One transcript bubble. Equatable on what it draws, so a redraw of `CoachView` (each composer
/// keypress, each streamed chunk of the newest reply) skips every bubble whose text did not change.
/// Without that, every visible reply re-parsed its Markdown on every keypress, which made typing
/// lag in proportion to the conversation.
private struct CoachBubble: View, Equatable {
    let message: ChatMessage
    /// The reply is still arriving, so there is nothing finished to copy, share or save yet.
    let streaming: Bool
    /// The time goes above the first message and after a long break.
    let stamped: Bool
    let onSave: (String) -> Void

    /// Between bubbles of one reply.
    static let gap: CGFloat = 3

    @AppStorage(WorkoutEquipmentPrefs.key) private var equipmentRaw = WorkoutEquipmentPrefs.defaultValue
    /// A brief is stored with its title in front, which shows as a caption rather than a bubble.
    private var isBrief: Bool { message.role == .assistant && message.text.hasPrefix(AICoachEngine.briefPrefix) }
    private var parts: [CoachWorkout.Part] {
        CoachWorkout.parts(of: CoachReply.memories(in: isBrief ? String(message.text.dropFirst(AICoachEngine.briefPrefix.count)) : message.text).text, equipment: WorkoutEquipmentPrefs.decode(equipmentRaw))
    }
    /// The parts with prose cut into bubbles. While the reply streams, the bubble still being written stays
    /// back and the typing dots stand in for it.
    private var shownParts: [CoachWorkout.Part] {
        let parts = parts
        return parts.enumerated().flatMap { index, part -> [CoachWorkout.Part] in
            guard case .text(let text) = part else { return [part] }
            let bubbles = CoachReply.bubbles(text)
            return (streaming && index == parts.count - 1 ? bubbles.dropLast() : bubbles[...]).map { .text($0) }
        }
    }
    /// A saved program is found again by its place among the reply's unsplit parts.
    private func workoutIndex(_ shown: Int) -> Int {
        let nth = shownParts.prefix(shown).filter { if case .workout = $0 { true } else { false } }.count
        return parts.indices.filter { if case .workout = parts[$0] { true } else { false } }[nth]
    }

    static func == (lhs: CoachBubble, rhs: CoachBubble) -> Bool {
        lhs.message == rhs.message && lhs.streaming == rhs.streaming && lhs.stamped == rhs.stamped
    }

    var body: some View {
        VStack(spacing: NoopMetrics.space3) {
            if stamped || isBrief { stamp }
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
            .animation(StrandMotion.interactive, value: shownParts.count)
            .onChangeCompat(of: shownParts.count) { _ in
                if streaming, message.role == .assistant { StrandHaptic.light.play() }
            }
    }

    private static let stampFormat: DateFormatter = {
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format
    }()

    private var stamp: some View {
        VStack(spacing: 2) {
            if isBrief { Text("Today's brief").fontWeight(.semibold) }
            Text(verbatim: Self.stampFormat.string(from: message.sentAt))
        }
        .font(StrandFont.caption)
        .foregroundStyle(StrandPalette.textTertiary)
        .frame(maxWidth: .infinity)
        .padding(.top, NoopMetrics.space2)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var content: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(StrandFont.body)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, NoopMetrics.space4)
                    .padding(.vertical, NoopMetrics.space3)
                    .background(NoopVisualStyle.chatBubble, in: ChatBubbleShape(side: .trailing))
                    .frame(maxWidth: 520, alignment: .trailing)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You said: \(message.text)")
        case .assistant:
            // Replies arrive as Markdown, one bubble a paragraph. User bubbles stay verbatim `Text`
            // so typed `*`/`#` never turn into surprise formatting.
            let shown = shownParts
            VStack(alignment: .leading, spacing: Self.gap) {
                if let reviewed = message.reviewed { CoachReviewedRow(payload: reviewed) }
                ForEach(Array(shown.enumerated()), id: \.offset) { index, part in
                    switch part {
                    case .text(let text):
                        // The typing dots carry the tail while more is on its way.
                        let shape = ChatBubbleShape(side: .leading, first: index == 0, last: index == shown.count - 1 && !streaming)
                        Markdown(text)
                            .markdownTheme(.strand)
                            #if os(macOS)
                            .textSelection(.enabled)
                            #endif
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, NoopMetrics.space4)
                            .padding(.vertical, NoopMetrics.space3 - 2)
                            .background(NoopVisualStyle.coachBubble, in: shape)
                            #if os(iOS)
                            .contentShape(.contextMenuPreview, shape)
                            #endif
                            .contextMenu { actions(copying: text) }
                            .padding(.trailing, 40)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Coach said: \(text)")
                            .transition(.scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity))
                    case .workout(let workout):
                        CoachWorkoutCard(workout: workout, programId: "coach-\(message.id.uuidString)-\(workoutIndex(index))")
                            .contextMenu { actions(copying: CoachWorkoutCard.plainText([part])) }
                            .padding(.vertical, NoopMetrics.space1)
                    case .unfinished where streaming:
                        Label("Writing your workout…", systemImage: "dumbbell")
                            .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                    case .unfinished, .unreadable:
                        Text("This workout did not arrive in one piece. Ask the coach to send it again.")
                            .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                CoachRememberedRow(messageId: message.id).padding(.top, NoopMetrics.space2)
            }
        }
    }

    /// Behind a long press, as in any chat. Share and Save take the whole reply.
    @ViewBuilder private func actions(copying text: String) -> some View {
        Button { copy(text) } label: { Label("Copy", icon: "doc.on.doc") }
        if !streaming {
            ShareLink(item: CoachWorkoutCard.plainText(parts)) { Label("Share", icon: "square.and.arrow.up") }
            Button { onSave(CoachWorkoutCard.plainText(parts)) } label: {
                Label("Save to Journal", icon: "square.and.pencil")
            }
        }
    }

    private func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
