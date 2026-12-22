import SwiftUI
import StrandDesign

/// Swipe through the coach's personalities. Nothing changes until the check mark is tapped.
struct CoachPersonalityPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(CoachPersonality.storageKey) private var chosen = CoachPersonality.standard
    @State private var shown = AICoachEngine.personality
    @State private var drag: CGFloat = 0
    @State private var pokes = 0

    private let all = CoachPersonality.allCases
    private var index: Int { all.firstIndex(of: shown) ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopMetrics.space6) {
                stage
                dots
                about
            }
            .padding(.top, NoopMetrics.space6)
            .padding(.bottom, NoopMetrics.space8)
            .contentShape(Rectangle())
            .simultaneousGesture(swipe)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background {
            ZStack(alignment: .top) {
                StrandPalette.surfaceBase
                LinearGradient(colors: [shown.tint.opacity(0.42), shown.tint.opacity(0.12), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 430)
            }
            .ignoresSafeArea()
        }
        #if os(iOS)
        .presentationDetents([.large])
        #else
        .frame(width: 460, height: 720)
        #endif
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                    .dashboardGlass(in: Circle())
            }
            .accessibilityLabel("Close")
            Spacer()
            Text("Personality")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                chosen = shown
                dismiss()
            } label: {
                Image(systemName: "checkmark")
                    .foregroundStyle(StrandPalette.surfaceBase)
                    .frame(width: 48, height: 48)
                    .background(StrandPalette.textPrimary, in: Circle())
                    .contentShape(Circle())
            }
            .opacity(shown == chosen ? 0.3 : 1)
            .disabled(shown == chosen)
            .accessibilityLabel("Save")
        }
        .font(StrandFont.headline)
        .buttonStyle(.plain)
        .padding(.horizontal, NoopMetrics.space4)
        .padding(.top, NoopMetrics.space4)
    }

    // MARK: Stage

    private var stage: some View {
        GeometryReader { geo in
            let step = geo.size.width * 0.62
            ZStack {
                ForEach(Array(all.enumerated()), id: \.element) { i, personality in
                    let distance = CGFloat(i - index) + drag / step
                    CoachAvatar(size: 208, animated: personality == shown, personality: personality,
                                pokes: personality == shown ? pokes : 0)
                        .scaleEffect(1 - min(abs(distance), 1) * 0.2)
                        .blur(radius: min(abs(distance), 1) * 6)
                        .opacity(1 - min(abs(distance), 1) * 0.45)
                        .rotationEffect(.degrees(Double(distance) * 8))
                        .offset(x: distance * step, y: abs(distance) * 24)
                        .onTapGesture { i == index ? pokes += 1 : show(i) }
                }
            }
            .frame(width: geo.size.width, height: 230)
        }
        .frame(height: 300)
        .overlay(alignment: .bottom) {
            Text(shown.quote)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, NoopMetrics.space6)
                .padding(.vertical, NoopMetrics.space5)
                .padding(.top, SpeechBubble.tail)
                .frame(maxWidth: 320)
                .rotationEffect(.degrees(shown.lean))
                // The shape leans itself: glass on a rotated view would fill the taller upright box.
                .dashboardGlass(in: SpeechBubble(tailAt: shown.lean < 0 ? 0.72 : 0.26, lean: shown.lean))
                .accessibilityLabel(Text(shown.name))
                .accessibilityValue(Text(shown.quote))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: show(index + 1)
                    case .decrement: show(index - 1)
                    @unknown default: break
                    }
                }
                .opacity(1 - min(abs(drag) / 90, 1))
                .id(shown)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
        }
    }

    /// Follows a sideways finger; an up or down one stays with the scroll view.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let atEnd = value.translation.width > 0 ? index == 0 : index == all.count - 1
                drag = value.translation.width * (atEnd ? 0.3 : 1)
            }
            .onEnded { value in
                guard drag != 0 else { return }
                let reach = value.predictedEndTranslation.width
                show(index + (reach < -90 ? 1 : reach > 90 ? -1 : 0))
            }
    }

    private func show(_ i: Int) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82)) {
            shown = all[min(max(i, 0), all.count - 1)]
            drag = 0
        }
    }

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.element) { i, personality in
                Button { show(i) } label: {
                    Circle()
                        .fill(personality == shown ? StrandPalette.textPrimary : StrandPalette.textTertiary.opacity(0.5))
                        .frame(width: 8, height: 8)
                        .frame(width: 24, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        // The speech bubble above is the adjustable VoiceOver control.
        .accessibilityHidden(true)
    }

    // MARK: About

    private var about: some View {
        VStack(spacing: NoopMetrics.space4) {
            Text(shown.name)
                .font(StrandFont.title1)
                .foregroundStyle(StrandPalette.textPrimary)
            CenteredFlow(spacing: NoopMetrics.space2) {
                ForEach(shown.traits, id: \.emoji) { trait in
                    HStack(spacing: NoopMetrics.space2) {
                        Text(verbatim: trait.emoji).accessibilityHidden(true)
                        Text(trait.name).foregroundStyle(StrandPalette.textPrimary)
                    }
                    .font(StrandFont.subhead.weight(.semibold))
                    .padding(.horizontal, NoopMetrics.space3)
                    .frame(minHeight: 36)
                    .dashboardGlass(in: Capsule())
                }
            }
            Text(shown.about)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
        }
        .padding(.horizontal, NoopMetrics.space6)
        .id(shown)
        .transition(.opacity)
    }
}

extension CoachPersonality {
    var name: LocalizedStringKey {
        switch self {
        case .analyst: return "Data nerd"
        case .protector: return "Protector"
        case .friend: return "Friend"
        case .commander: return "Commander"
        }
    }
}

private extension CoachPersonality {
    var quote: LocalizedStringKey {
        switch self {
        case .analyst: return "Your HRV climbs after early nights. Want to see the pattern?"
        case .protector: return "Your body is asking for a quieter day. Let’s listen."
        case .friend: return "Three good nights in a row. I’m proud of you!"
        case .commander: return "You’re recovered. Shoes on, let’s go."
        }
    }

    var traits: [(emoji: String, name: LocalizedStringKey)] {
        switch self {
        case .analyst: return [("🔬", "Precise"), ("💡", "Curious"), ("📈", "Analytical")]
        case .protector: return [("🛟", "Caring"), ("🌿", "Calm"), ("⚖️", "Balanced")]
        case .friend: return [("🤗", "Warm"), ("🎉", "Positive"), ("🫶", "Supportive")]
        case .commander: return [("🎯", "Focused"), ("⚡️", "Direct"), ("🏔️", "Driven")]
        }
    }

    var about: LocalizedStringKey {
        switch self {
        case .analyst: return "Digs into your numbers, spots patterns and trends, and explains in plain words what is behind them."
        case .protector: return "Watches your limits, points out risks early, and favours balance and recovery so you stay healthy for the long run."
        case .friend: return "Asks how you are doing, celebrates small wins with you, and gives gentle nudges without any pressure."
        case .commander: return "Gets straight to the point, tells you what matters today, and gives clear instructions that keep you moving."
        }
    }

    /// How far its speech bubble leans, in degrees.
    var lean: Double {
        switch self {
        case .analyst: return 0
        case .protector: return -3
        case .friend: return 3
        case .commander: return -1.5
        }
    }
}

/// A rounded bubble whose tail points up at the speaker. The tail takes the top `tail` points of the rect.
private struct SpeechBubble: Shape {
    static let tail: CGFloat = 16
    /// Where the tail sits, as a share of the width.
    let tailAt: CGFloat
    /// In degrees, round the middle.
    let lean: Double

    func path(in rect: CGRect) -> Path {
        let top = rect.minY + Self.tail
        let x = rect.minX + rect.width * tailAt
        let side: CGFloat = tailAt < 0.5 ? 1 : -1
        var tail = Path()
        tail.move(to: CGPoint(x: x - 20 * side, y: top + 1))
        tail.addQuadCurve(to: CGPoint(x: x + 10 * side, y: rect.minY), control: CGPoint(x: x - 2 * side, y: top - 2))
        tail.addQuadCurve(to: CGPoint(x: x + 16 * side, y: top + 1), control: CGPoint(x: x + 9 * side, y: top - 5))
        tail.closeSubpath()
        let bubble = Path(roundedRect: CGRect(x: rect.minX, y: top, width: rect.width, height: rect.height - Self.tail),
                          cornerRadius: 26, style: .continuous)
        let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .rotated(by: lean * .pi / 180)
            .translatedBy(x: -rect.midX, y: -rect.midY)
        if #available(iOS 17, macOS 14, *) { return bubble.union(tail).applying(turn) }
        var both = bubble
        both.addPath(tail)
        return both.applying(turn)
    }
}

/// Rows of chips, each row centred.
private struct CenteredFlow: Layout {
    let spacing: CGFloat

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(view: LayoutSubview, size: CGSize)]] {
        var rows: [[(view: LayoutSubview, size: CGSize)]] = [[]]
        var used: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if used > 0, used + size.width > width {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append((view, size))
            used += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width: width)
        let widths = rows.map { $0.map(\.size.width).reduce(0, +) + spacing * CGFloat(max($0.count - 1, 0)) }
        let heights = rows.map { $0.map(\.size.height).max() ?? 0 }
        return CGSize(width: width.isFinite ? width : widths.max() ?? 0,
                      height: heights.reduce(0, +) + spacing * CGFloat(rows.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let height = row.map(\.size.height).max() ?? 0
            var x = bounds.midX - (row.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(row.count - 1, 0))) / 2
            for item in row {
                item.view.place(at: CGPoint(x: x, y: y + (height - item.size.height) / 2),
                                proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += height + spacing
        }
    }
}
