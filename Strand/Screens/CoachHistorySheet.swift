import SwiftUI
import StrandDesign
import WhoopStore

/// The Coach's earlier conversations. Tapping one reopens it; a long press deletes it.
///
/// A sheet over a `ScreenScaffold`, like `CoachSettingsView`, so it behaves the same in every place
/// CoachView appears (macOS route, iPhone tab root, iPhone pillar sheet).
struct CoachHistorySheet: View {
    @EnvironmentObject var coach: AICoachEngine
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: CoachConversationSummary?

    var body: some View {
        ScreenScaffold(title: "Chats",
                       subtitle: "Your earlier conversations with the coach, kept on this device.",
                       topBackground: liquidScaffoldSky(),
                       trailing: {
                           Button("Done") { dismiss() }
                               .buttonStyle(.plain)
                               .font(StrandFont.subhead)
                               .foregroundStyle(StrandPalette.accent)
                       }) {
            Button {
                coach.newConversation()
                dismiss()
            } label: {
                Label("New chat", icon: "square.and.pencil")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(NoopMetrics.space4)
                    .contentShape(Rectangle())
                    .dashboardGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(coach.sending)

            if coach.conversations.isEmpty {
                Text("No saved chats yet.")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .padding(.top, NoopMetrics.space4)
            } else {
                StrandCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(coach.conversations.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { Divider().padding(.leading, NoopMetrics.space4) }
                            row(item)
                        }
                    }
                }
            }
        }
        .task { await coach.refreshConversations() }
        .confirmationDialog("Delete this chat?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible,
                            presenting: pendingDelete) { item in
            Button("Delete", role: .destructive) { coach.deleteConversation(item.id) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ item: CoachConversationSummary) -> some View {
        let isOpen = item.id == coach.conversationId && !coach.messages.isEmpty
        return Button {
            Task {
                await coach.openConversation(item.id)
                dismiss()
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(item.title))
                        .font(StrandFont.body.weight(.semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)
                    Text(Self.date(item.updatedAt))
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                Spacer(minLength: 0)
                if isOpen {
                    Image(icon: "checkmark")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityLabel("Open")
                }
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.space3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(coach.sending)
        .contextMenu {
            Button(role: .destructive) { pendingDelete = item } label: { Label("Delete", icon: "trash") }
        }
    }

    /// The first line of the opening message, without the brief's heading or Markdown marks.
    static func title(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let brief = String(localized: "Today's brief")
        let first = lines.first { !$0.isEmpty && $0 != brief } ?? lines.first ?? ""
        let plain = first.trimmingCharacters(in: CharacterSet(charactersIn: "#*_>- "))
        return plain.isEmpty ? String(localized: "Chat") : plain
    }

    /// "Today, 08:12", "Yesterday", or a short date.
    static func date(_ epoch: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }
}
