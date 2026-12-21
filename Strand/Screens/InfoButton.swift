import SwiftUI
import StrandDesign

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
    @State private var shown = false

    var body: some View {
        Button { shown = true } label: {
            Image(icon: "info.circle")
                .font(StrandFont.glyph(17))
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The tap area stays 44 pt without pushing the title's row apart.
        .padding(-12)
        .accessibilityLabel(Text("About"))
        .accessibilityHint(Text(title))
        .sheet(isPresented: $shown) { InfoSheet(title: title, items: items) }
    }
}

private struct InfoSheet: View {
    let title: LocalizedStringKey
    let items: [InfoButton.Item]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScreenScaffold(title: title, isSheet: true, onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: NoopMetrics.space5) {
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
