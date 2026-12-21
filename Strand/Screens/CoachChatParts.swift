import SwiftUI
import StrandDesign

/// "Reviewed your recent numbers" above a reply. It opens the text that was sent, word for word.
struct CoachReviewedRow: View {
    let payload: String
    @State private var shown = false

    var body: some View {
        Button { shown = true } label: {
            HStack(spacing: NoopMetrics.space2) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(ScoreRamp.recovery.tip)
                Text("Reviewed your recent numbers")
                Image(systemName: "chevron.right").font(StrandFont.glyph(10, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textSecondary)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Shows what was sent"))
        .sheet(isPresented: $shown) { CoachPayloadSheet(payload: payload) }
    }
}

private struct CoachPayloadSheet: View {
    let payload: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScreenScaffold(title: "What was sent", subtitle: "Word for word, to the provider you chose.",
                       isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                NoopCard {
                    // The payload is English by design: it is written for the model.
                    Text(verbatim: payload)
                        .font(StrandFont.caption.monospaced())
                        .foregroundStyle(StrandPalette.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("Your question, this chat, the coach instructions and the list of exercises that fit your equipment went along with it.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 560, height: 640)
        #endif
        .background(StrandPalette.surfaceBase)
    }
}

/// What a reply saved to memory, with a way back.
struct CoachRememberedRow: View {
    let messageId: UUID
    @ObservedObject private var store = CoachMemoryStore.shared

    var body: some View {
        ForEach(store.memories.filter { $0.messageId == messageId }) { memory in
            HStack(spacing: NoopMetrics.space3) {
                Image(systemName: "bookmark.fill").foregroundStyle(StrandPalette.metricPurple).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Remembered").font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    Text(verbatim: memory.text).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Undo") { withAnimation(StrandMotion.interactive) { store.remove(memory.id) } }
                    .buttonStyle(.plain)
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(StrandPalette.accent)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.space1)
            .background(StrandPalette.metricPurple.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// Three dots while the next bubble is on its way.
struct CoachTypingBubble: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var up = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle().fill(StrandPalette.textTertiary)
                    .frame(width: 7, height: 7)
                    .offset(y: up ? -3 : 2)
                    .animation(motion.poseStill(reduceMotion) ? nil : .easeInOut(duration: 0.45).repeatForever().delay(Double(index) * 0.15), value: up)
            }
        }
        .padding(.horizontal, NoopMetrics.space4)
        .frame(height: 40)
        .background(StrandPalette.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onAppear { up = !reduceMotion }
        .accessibilityLabel(Text("Coach is thinking…"))
    }
}

/// The memory list in the coach's settings. Each row can be taken out, and put back while the screen is open.
struct CoachMemoryCard: View {
    @ObservedObject private var store = CoachMemoryStore.shared
    @State private var removed: CoachMemory?

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                HStack {
                    Text("Memory").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: 8)
                    InfoButton(title: "Memory", items: [
                        .init(symbol: "bookmark.fill", title: "You decide what stays",
                              text: "Tell the coach \"remember that I train before work\" and it appears here.",
                              tint: StrandPalette.metricPurple),
                        .init(symbol: "lock.fill", title: "Kept on this device",
                              text: "It goes to your provider only together with a question."),
                    ])
                }
                if store.memories.isEmpty, removed == nil {
                    Text("Nothing yet. Tell the coach to remember something.")
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(store.memories) { memory in
                    row(memory.text, action: "Remove", tint: StrandPalette.textSecondary) {
                        removed = memory
                        store.remove(memory.id)
                    }
                }
                if let removed {
                    row(String(localized: "Removed: \(removed.text)"), action: "Undo", tint: StrandPalette.accent) {
                        store.restore(removed)
                        self.removed = nil
                    }
                    .foregroundStyle(StrandPalette.textTertiary)
                }
            }
        }
    }

    private func row(_ text: String, action: LocalizedStringKey, tint: Color, perform: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space3) {
            Text(verbatim: text).font(StrandFont.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action) { withAnimation(StrandMotion.interactive, perform) }
                .buttonStyle(.plain)
                .font(StrandFont.subhead.weight(.semibold))
                .foregroundStyle(tint)
                .frame(minHeight: 44)
        }
        .foregroundStyle(StrandPalette.textPrimary)
    }
}
