import SwiftUI

private struct InsideCardKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// True for everything inside a card, or on a page laid out flat. Cards, tiles and panels read it and draw no surface of their own,
    /// so nested content is grouped by spacing and dividers, never by a second box.
    var isInsideCard: Bool {
        get { self[InsideCardKey.self] }
        set { self[InsideCardKey.self] = newValue }
    }
}

/// The tinted capsule behind a badge. Inside a card the badge is plain coloured text instead.
private struct BadgeCapsule: ViewModifier {
    let tint: Color
    let horizontal: CGFloat
    let vertical: CGFloat
    @Environment(\.isInsideCard) private var isInsideCard

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, isInsideCard ? 0 : horizontal)
            .padding(.vertical, isInsideCard ? 0 : vertical)
            .background(tint.opacity(isInsideCard ? 0 : 0.14), in: Capsule(style: .continuous))
    }
}

public extension View {
    func badgeCapsule(_ tint: Color, horizontal: CGFloat = 10, vertical: CGFloat = 5) -> some View {
        modifier(BadgeCapsule(tint: tint, horizontal: horizontal, vertical: vertical))
    }
}
