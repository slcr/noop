import SwiftUI
import StrandDesign

/// The coach's note on a page: two sentences, or an invitation to ask for them. A tap on a note opens the
/// chat with it. Nothing shows until the coach is connected and may use the data.
struct CoachNoteCard: View {
    let page: CoachPage

    @EnvironmentObject private var coach: AICoachEngine
    @EnvironmentObject private var router: NavRouter
    /// Observed so the card notices when today's data arrives.
    @EnvironmentObject private var repo: Repository
    @AppStorage("noop.coachEnabled") private var coachEnabled = true

    private var writing: Bool { coach.writingNote == page }
    private var writesItself: Bool { coach.writingNote == nil && coach.shouldWriteNoteItself(for: page) }

    var body: some View {
        if coachEnabled, coach.canWriteNotes {
            Button(action: tap) {
                NoopCard {
                    HStack(spacing: NoopMetrics.space3) {
                        CoachAvatar(size: 38, animated: writing, thinking: writing)
                        VStack(alignment: .leading, spacing: 2) {
                            if writing {
                                Text("Coach is thinking…").foregroundStyle(StrandPalette.textSecondary)
                            } else if let note = coach.note(for: page) {
                                Text(verbatim: note.text).foregroundStyle(StrandPalette.textPrimary)
                            } else {
                                Text(verbatim: page.invitation).foregroundStyle(StrandPalette.textPrimary)
                                if let error = coach.noteErrors[page] {
                                    Text(verbatim: error).font(StrandFont.footnote).foregroundStyle(StrandPalette.statusCritical)
                                }
                            }
                        }
                        .font(StrandFont.subhead)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(StrandFont.glyph(12, weight: .semibold))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .opacity(writing ? 0 : 1)
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(LiquidPressStyle())
            .disabled(writing)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(coach.note(for: page) == nil ? Text("Writes a short note") : Text("Opens the chat"))
            // Turns true once the day's data is loaded and no other page is writing.
            .task(id: writesItself) {
                // Its own task: leaving the page must not cancel the request halfway.
                if writesItself { Task { await coach.writeNote(for: page) } }
            }
        }
    }

    private func tap() {
        if let note = coach.note(for: page) {
            coach.discuss(note)
            router.openCoach()
        } else {
            Task { await coach.writeNote(for: page) }
        }
    }
}
