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
        .background(tint.opacity(0.16), in: Circle())
        .accessibilityHidden(true)
    }
}

/// The round "i" beside a title. It opens a short sheet, so a screen can stay free of explanations.
struct InfoButton: View {
    struct Item: Identifiable {
        let symbol: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        var tint: Color = StrandPalette.accent
        var id: String { symbol }
    }

    let title: LocalizedStringKey
    let items: [Item]
    /// Plain text under the title, for a sheet about one thing.
    var paragraphs: [LocalizedStringKey] = []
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
        .sheet(isPresented: $shown) { InfoSheet(title: title, items: items, paragraphs: paragraphs) }
    }
}

extension InfoButton {
    /// For a sheet about one thing: its title and what there is to know.
    init(_ title: LocalizedStringKey, _ paragraphs: [LocalizedStringKey]) {
        self.init(title: title, items: [], paragraphs: paragraphs)
    }
}

/// A switch with its explanation behind the "i", so a page of switches stays short.
struct InfoToggle: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    /// False greys out the switch only. The explanation stays reachable.
    var enabled = true
    var info: [LocalizedStringKey] = []

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            Text(title)
                .font(StrandFont.body)
                .foregroundStyle(enabled ? StrandPalette.textPrimary : StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if !info.isEmpty { InfoButton(title, info) }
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

private struct InfoSheet: View {
    let title: LocalizedStringKey
    let items: [InfoButton.Item]
    let paragraphs: [LocalizedStringKey]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScreenScaffold(title: title, isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.space5) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    Text(paragraphs[index]).font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: NoopMetrics.space4) {
                        Image(icon: item.symbol)
                            .font(StrandFont.glyph(18, weight: .semibold))
                            .foregroundStyle(item.tint)
                            .frame(width: 40, height: 40)
                            .background(item.tint.opacity(0.14), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                            Text(item.text).font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 440, height: 460)
        #endif
        .background(StrandPalette.surfaceBase)
    }
}
