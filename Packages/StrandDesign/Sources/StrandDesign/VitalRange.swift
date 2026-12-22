import SwiftUI

/// One vital against its usual range. Today's card and the Home Screen widget both draw from this, so the
/// two cannot place the same reading differently.
public struct VitalRangeItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let symbol: String
    public let number: String
    public let unit: String
    public let value: Double
    /// nil when the reading has no range verdict (raw or unverified): the row then shows a plain track.
    public let range: ClosedRange<Double>?
    /// Why there is no range yet, shown in the track's place.
    public let note: String?

    public init(id: String, title: String, symbol: String, number: String, unit: String,
                value: Double, range: ClosedRange<Double>?, note: String? = nil) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.number = number
        self.unit = unit
        self.value = value
        self.range = range
        self.note = note
    }

    var state: DashboardRange? { DashboardRange(value: value, range: range) }

    var spoken: String {
        let reading = "\(title), \(number) \(unit)"
        switch state {
        case .below?: return "\(reading), " + String(localized: "Below range", bundle: .module)
        case .within?: return "\(reading), " + String(localized: "In range", bundle: .module)
        case .above?: return "\(reading), " + String(localized: "Above range", bundle: .module)
        case nil: return note.map { "\(reading), \($0)" } ?? reading
        }
    }
}

public enum VitalRangeSummary {
    /// Readings without a range are left out of both counts: they have no verdict to add.
    public static func counts(_ items: [VitalRangeItem]) -> (inside: Int, outside: Int) {
        let states = items.compactMap(\.state)
        let inside = states.filter { $0 == .within }.count
        return (inside, states.count - inside)
    }

    /// The one-line verdict, or nil when nothing could be compared.
    public static func headline(_ items: [VitalRangeItem]) -> String? {
        let (inside, outside) = counts(items)
        if inside + outside == 0 { return nil }
        if outside == 0 {
            // "All" would speak for the readings that have no verdict yet.
            return inside == items.count ? String(localized: "All in range", bundle: .module)
                : String(localized: "\(inside) in range", bundle: .module)
        }
        if inside == 0 { return String(localized: "\(outside) outside range", bundle: .module) }
        return String(localized: "\(inside) in range, \(outside) outside", bundle: .module)
    }
}

/// The horizontal range track. The middle half is the usual range, the outer quarters leave room for
/// readings beyond it.
public struct VitalRangeTrack: View {
    private let value: Double
    private let range: ClosedRange<Double>?
    @Environment(\.colorScheme) private var scheme

    public init(value: Double, range: ClosedRange<Double>?) {
        self.value = value
        self.range = range
    }

    public var body: some View {
        let ink: MetricInk = scheme == .dark ? .dark : .light
        let state = DashboardRange(value: value, range: range)
        Canvas { context, size in
            let mid = size.height / 2
            let inset: CGFloat = 5
            let length = max(0, size.width - 2 * inset)
            func bar(_ from: CGFloat, _ to: CGFloat, _ color: Color) {
                let rect = CGRect(x: inset + length * from, y: mid - 3, width: length * (to - from), height: 6)
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color))
            }
            bar(0, 1, ink.secondary.opacity(0.14))
            guard let state, let range else { return }
            bar(0.25, 0.75, ink.green.opacity(state == .within ? 0.45 : 0.25))
            let center = CGPoint(x: inset + length * DashboardRange.position(value, in: range), y: mid)
            let dot = Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
            context.fill(dot, with: .color(state.color(ink)))
            context.stroke(dot, with: .color(MetricInk.rim), lineWidth: 1.5)
        }
        .frame(height: 13)
        .accessibilityHidden(true)
    }
}

/// A verdict in words over the range track, with the two ends of the usual range written under it.
public struct VitalRangeVerdict: View {
    private let title: String
    private let value: Double
    private let range: ClosedRange<Double>
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var labelHeight: CGFloat = 16

    public init(_ title: String, value: Double, range: ClosedRange<Double>) {
        self.title = title
        self.value = value
        self.range = range
    }

    public var body: some View {
        let ink: MetricInk = scheme == .dark ? .dark : .light
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            if let state = DashboardRange(value: value, range: range) {
                HStack(spacing: 6) {
                    Image(systemName: state.symbol).accessibilityHidden(true)
                    Text(title).fixedSize(horizontal: false, vertical: true)
                }
                .font(StrandFont.headline)
                .foregroundStyle(state.color(ink, text: true))
            }
            VStack(spacing: 2) {
                VitalRangeTrack(value: value, range: range)
                // The track keeps the usual range in its middle half, so its ends sit at a quarter and three quarters.
                Canvas { context, size in
                    for (edge, at) in [(range.lowerBound, 0.25), (range.upperBound, 0.75)] {
                        context.draw(Text(verbatim: "\(Int(edge.rounded()))").font(StrandFont.captionNumber)
                            .foregroundColor(ink.secondary),
                                     at: CGPoint(x: 5 + (size.width - 10) * at, y: size.height / 2))
                    }
                }
                .frame(height: labelHeight)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Label, range track and value on one line.
public struct VitalRangeRow: View {
    private let item: VitalRangeItem
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ item: VitalRangeItem) {
        self.item = item
    }

    private var ink: MetricInk { scheme == .dark ? .dark : .light }

    private var label: some View {
        HStack(spacing: 6) {
            Image(systemName: item.symbol)
                .font(StrandFont.glyph(12, weight: .semibold))
                .foregroundStyle(ink.icon)
                .frame(width: 16)
            Text(item.title)
                .font(StrandFont.rounded(14, weight: .semibold))
                .foregroundStyle(ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(item.number)
                .font(StrandFont.number(16))
                .foregroundStyle(item.state.map { $0 == .within ? ink.primary : $0.color(ink, text: true) } ?? ink.primary)
            Text(item.unit)
                .font(StrandFont.caption)
                .foregroundStyle(ink.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    @ViewBuilder private var track: some View {
        if item.range == nil, let note = item.note {
            Text(note)
                .font(StrandFont.caption)
                .foregroundStyle(ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VitalRangeTrack(value: item.value, range: item.range)
        }
    }

    public var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { label; Spacer(minLength: 8); reading }
                    track
                }
            } else {
                HStack(spacing: 10) {
                    label.frame(width: 108, alignment: .leading)
                    track
                    reading.frame(width: 70, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.spoken))
    }
}

/// The vitals side by side on upright rails. Every rail puts its own usual range in the middle half, so
/// one soft band runs behind them all. Only a dot that has left it takes a colour.
public struct VitalRails: View {
    private let items: [VitalRangeItem]
    private let railHeight: CGFloat
    private let large: Bool
    /// For renderings that keep only opacity: the reading stands out by brightness.
    private let flat: Bool
    @Environment(\.colorScheme) private var scheme

    public init(_ items: [VitalRangeItem], railHeight: CGFloat, large: Bool = false, flat: Bool = false) {
        self.items = items
        self.railHeight = railHeight
        self.large = large
        self.flat = flat
    }

    private var ink: MetricInk { scheme == .dark ? .dark : .light }

    private var rails: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(max(1, items.count))
            let inset = DashboardMarker.reach
            let length = size.height - 2 * inset
            for (index, item) in items.enumerated() {
                let x = step * (CGFloat(index) + 0.5)
                let track: CGFloat = large ? 10 : 7
                func bar(_ from: CGFloat, _ to: CGFloat, _ color: Color) {
                    let rect = CGRect(x: x - track / 2, y: inset + length * from + 1.5,
                                      width: track, height: length * (to - from) - 3)
                    context.fill(Path(roundedRect: rect, cornerRadius: min(track, rect.height) / 2), with: .color(color))
                }
                let quiet = ink.secondary.opacity(0.12)
                guard let range = item.range, let state = item.state else {
                    bar(0, 1, quiet)
                    continue
                }
                bar(0, 0.25, quiet)
                bar(0.25, 0.75, ink.secondary.opacity(flat ? 0.5 : 0.35))
                bar(0.75, 1, quiet)
                let y = inset + length * (1 - DashboardRange.position(item.value, in: range))
                if flat {
                    context.fill(Path(ellipseIn: CGRect(x: x - 7, y: y - 7, width: 14, height: 14)), with: .color(.white))
                } else {
                    DashboardMarker.draw(&context, at: CGPoint(x: x, y: y), tint: state == .within ? ink.primary : state.color(ink))
                }
            }
        }
        .frame(height: railHeight)
        .accessibilityHidden(true)
    }

    private func reading(_ item: VitalRangeItem) -> some View {
        VStack(spacing: 0) {
            Text(item.number)
                .font(StrandFont.number(large ? 20 : 16))
                .foregroundStyle(item.state.map { $0 == .within ? ink.primary : $0.color(ink, text: true) } ?? ink.primary)
            if large {
                Text(item.unit).font(StrandFont.rounded(11, weight: .medium)).foregroundStyle(ink.secondary)
            }
            Text(item.title)
                .font(StrandFont.rounded(large ? 12 : 10, weight: .semibold))
                .foregroundStyle(ink.secondary)
                .padding(.top, large ? 4 : 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.spoken))
    }

    public var body: some View {
        VStack(spacing: large ? 10 : 5) {
            rails
            HStack(spacing: 0) { ForEach(items) { reading($0) } }
        }
    }
}
