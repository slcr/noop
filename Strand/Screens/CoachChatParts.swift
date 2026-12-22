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
        .background(NoopVisualStyle.coachBubble, in: ChatBubbleShape(side: .leading))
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

/// A chat bubble. Bubbles of one reply sit close together with tight corners between them, and the last has the tail.
struct ChatBubbleShape: Shape {
    let side: HorizontalAlignment
    var first = true, last = true

    func path(in rect: CGRect) -> Path {
        let round = min(20, rect.height / 2), tight = min(6, round)
        let top = first ? round : tight, bottom = last ? round : tight
        // Drawn with the tail on the left, then mirrored for the wearer's side.
        var path = Path()
        path.move(to: CGPoint(x: 0, y: top))
        path.addArc(tangent1End: .zero, tangent2End: CGPoint(x: top, y: 0), radius: top)
        path.addArc(tangent1End: CGPoint(x: rect.width, y: 0), tangent2End: CGPoint(x: rect.width, y: round), radius: round)
        path.addArc(tangent1End: CGPoint(x: rect.width, y: rect.height),
                    tangent2End: CGPoint(x: rect.width - round, y: rect.height), radius: round)
        if last {
            path.addLine(to: CGPoint(x: 16, y: rect.height))
            path.addQuadCurve(to: CGPoint(x: 5, y: rect.height - 4), control: CGPoint(x: 9, y: rect.height))
            path.addQuadCurve(to: CGPoint(x: -6, y: rect.height), control: CGPoint(x: 1, y: rect.height))
            path.addQuadCurve(to: CGPoint(x: 0, y: rect.height - 14), control: CGPoint(x: 0, y: rect.height - 5))
        } else {
            path.addArc(tangent1End: CGPoint(x: 0, y: rect.height), tangent2End: CGPoint(x: 0, y: rect.height - bottom), radius: bottom)
        }
        path.closeSubpath()
        if side == .trailing {
            path = path.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -rect.width, y: 0))
        }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

extension AICoachEngine {
    /// Where a question goes and when.
    var privacyTexts: [LocalizedStringResource] {
        [provider == .custom
            ? "Coach talks only to the server URL you set. Point it at a local model (Ollama, LM Studio, llama.cpp) to keep everything on your own machine."
            : "This is the only feature that leaves \(Platform.deviceNounPhrase). It sends a summary of your metrics to \(provider.displayName) using your own key.",
         automaticNotes
            ? "Nothing is sent until you ask. If you let the coach use your data, some pages also ask for a short note once a day. You can turn that off in the coach’s settings."
            : "Nothing is sent until you ask."]
    }
}

/// What leaves the device, and when.
struct CoachPrivacyNote: View {
    @EnvironmentObject private var coach: AICoachEngine

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                ForEach(coach.privacyTexts.indices, id: \.self) { Text(coach.privacyTexts[$0]) }
            }
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(icon: "lock.shield")
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .accessibilityElement(children: .combine)
    }
}
