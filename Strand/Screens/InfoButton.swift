import SwiftUI
import StrandDesign

/// The mark for "tap to learn more": an "i" on a soft chip in the accent colour. Drawn from shapes, because
/// the icon font's "i" carries a serif that pulls it off centre.
struct InfoMark: View {
    var tint: Color = StrandPalette.accent
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat = 22, tint: Color = StrandPalette.accent) {
        self.tint = tint
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        VStack(spacing: size * 0.09) {
            Circle().frame(width: size * 0.135, height: size * 0.135)
            Capsule().frame(width: size * 0.115, height: size * 0.32)
        }
        .foregroundStyle(tint)
        .frame(width: size, height: size)
        // The card colour underneath keeps the chip readable on the coloured sky as well.
        .background(tint.opacity(0.16), in: Circle())
        .background(StrandPalette.surfaceRaised, in: Circle())
        .accessibilityHidden(true)
    }
}

/// The round "i" beside a title. It opens a short sheet, so a screen can stay free of explanations.
struct InfoButton: View {
    /// One point of the sheet: an icon, an optional title and what there is to know.
    struct Item {
        let symbol: String
        var title: LocalizedStringKey? = nil
        let text: LocalizedStringResource
        var tint: Color = StrandPalette.accent
    }

    let title: LocalizedStringKey
    /// The picture at the top of the sheet.
    var symbol: String = "lightbulb.fill"
    var tint: Color = StrandPalette.accent
    var items: [Item] = []
    /// Plain text under the title. The first sentences lead, the rest follows in short paragraphs.
    var paragraphs: [LocalizedStringResource] = []
    /// The limits of a reading, set apart at the end of the sheet.
    var note: LocalizedStringResource? = nil
    @State private var shown = false

    var body: some View {
        Button { shown = true } label: {
            InfoMark()
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(LiquidPressStyle())
        // The tap area stays 44 pt without pushing the title's row apart.
        .padding(-12)
        .accessibilityLabel(Text("About"))
        .accessibilityHint(Text(title))
        .help(Text(title))
        .sheet(isPresented: $shown) {
            InfoSheet(title: title, symbol: symbol, tint: tint, items: items, paragraphs: paragraphs, note: note)
        }
    }
}

extension InfoButton {
    /// For a sheet about one thing: its title and what there is to know.
    init(_ title: LocalizedStringKey, _ paragraphs: [LocalizedStringResource],
         symbol: String = "lightbulb.fill", tint: Color = StrandPalette.accent) {
        self.init(title: title, symbol: symbol, tint: tint, paragraphs: paragraphs)
    }
}

/// Breaks a long explanation into short paragraphs at sentence ends, in every language, so no sheet opens
/// on a wall of text.
enum ReadableText {
    static func paragraphs(_ text: String, limit: Int = 130) -> [String] {
        var result: [String] = [], current = ""
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .localized]) { sentence, _, _, _ in
            guard let sentence else { return }
            if !current.isEmpty, current.count + sentence.count > limit {
                result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
            current += sentence
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? result : result + [rest]
    }
}

/// A switch with its explanation behind the "i", so a page of switches stays short.
struct InfoToggle: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    /// False greys out the switch only. The explanation stays reachable.
    var enabled = true
    var symbol: String = "lightbulb.fill"
    var info: [LocalizedStringResource] = []

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            Text(title)
                .font(StrandFont.body)
                .foregroundStyle(enabled ? StrandPalette.textPrimary : StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if !info.isEmpty { InfoButton(title, info, symbol: symbol) }
            Spacer(minLength: NoopMetrics.space2)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(StrandPalette.accent)
                .disabled(!enabled)
        }
        .frame(minHeight: NoopButtonMetrics.minHitTarget)
    }
}

/// A badge that flags how far a reading can be trusted, with the reason behind the "i".
struct BadgeNote: View {
    let title: LocalizedStringKey
    let tint: Color
    let info: LocalizedStringResource

    init(_ title: LocalizedStringKey, tint: Color, info: LocalizedStringResource) {
        self.title = title; self.tint = tint; self.info = info
    }

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            SourceBadge(title, tint: tint)
            InfoButton(title, [info], symbol: "moon.stars.fill", tint: tint)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
    }
}

/// Everything an "i" opens. Also used directly where a longer note has its own button.
struct InfoSheet: View {
    let title: LocalizedStringKey
    var symbol: String = "lightbulb.fill"
    var tint: Color = StrandPalette.accent
    var items: [InfoButton.Item] = []
    var paragraphs: [LocalizedStringResource] = []
    var note: LocalizedStringResource? = nil
    @Environment(\.dismiss) private var dismiss
    /// The content's own height, so a short answer opens a short sheet.
    @State private var height: CGFloat = 340

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopMetrics.space5) {
                header
                let lines = paragraphs.flatMap { ReadableText.paragraphs(String(localized: $0)) }
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                        ForEach(lines.indices, id: \.self) { index in
                            Text(verbatim: lines[index])
                                .font(StrandFont.body)
                                .foregroundStyle(index == 0 ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: NoopMetrics.space6) {
                        ForEach(items.indices, id: \.self) { row(items[$0]) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let note { noteRow(note) }
            }
            .padding(.horizontal, NoopMetrics.space5)
            .padding(.top, NoopMetrics.sectionGap)
            .padding(.bottom, NoopMetrics.space5)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { height = proxy.size.height }
                    .onChangeCompat(of: proxy.size.height) { height = $0 }
            })
        }
        .background(alignment: .top) { glow }
        #if os(iOS)
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height), .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 460, height: min(max(height, 200), 620))
        #endif
        .background(StrandPalette.surfaceBase.ignoresSafeArea())
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                Image(icon: symbol)
                    .font(StrandFont.glyph(34, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(height: NoopMetrics.compactControlSize)
                    .accessibilityHidden(true)
                Text(title)
                    .font(StrandFont.rounded(26, weight: .bold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: NoopMetrics.space3)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(StrandFont.glyph(15, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
            }
            .nativeLiquidGlassHeaderButton()
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
        }
    }

    private func row(_ item: InfoButton.Item) -> some View {
        HStack(alignment: .top, spacing: NoopMetrics.space4) {
            Image(icon: item.symbol)
                .font(StrandFont.glyph(20, weight: .semibold))
                .foregroundStyle(item.tint)
                .frame(width: NoopMetrics.rowIconWidth, height: NoopMetrics.rowIconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                if let title = item.title {
                    Text(title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let lines = ReadableText.paragraphs(String(localized: item.text))
                ForEach(lines.indices, id: \.self) { index in
                    Text(verbatim: lines[index]).font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // One line without a title sits level with the middle of its icon.
            .frame(minHeight: NoopMetrics.rowIconWidth, alignment: item.title == nil ? .leading : .topLeading)
        }
        .accessibilityElement(children: .combine)
    }

    private func noteRow(_ note: LocalizedStringResource) -> some View {
        Text(note).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The topic's colour behind the header, with the grain the scenes carry.
    private var glow: some View {
        RadialGradient(colors: [tint.opacity(0.26), .clear], center: .topLeading, startRadius: 0, endRadius: 300)
            .overlay(AtmosphericGrainOverlay(fadesBottom: true))
            .frame(height: 260)
            .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
