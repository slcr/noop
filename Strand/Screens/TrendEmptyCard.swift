import StrandDesign
import SwiftUI

/// What a trend card shows until it has a line to draw: what is missing, what to do about it, and how far
/// along the wearer is. Shared by Trends and the hosted Today cards so they give the same guidance.
struct TrendEmptyCard: View {
    let title: LocalizedStringKey
    let headline: LocalizedStringKey
    let message: LocalizedStringKey
    var tint: Color = StrandPalette.accent
    var progress: Progress? = nil

    struct Progress {
        enum Unit { case nights, days }
        let have: Int
        let need: Int
        let unit: Unit
    }

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.cardInnerSpacing) {
                Text(title).strandOverline()
                GhostTrend()
                    .stroke(LinearGradient(colors: [tint.opacity(0.15), tint.opacity(0.6)],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 7]))
                    .frame(height: NoopMetrics.controlHeight)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                    Text(headline)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text(message)
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let progress { progressRow(progress) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func progressRow(_ p: Progress) -> some View {
        let have = min(p.have, p.need)
        return HStack(spacing: NoopMetrics.space3) {
            PipBar(value: Double(have), range: 0...Double(p.need), segments: p.need,
                   tint: tint, height: NoopMetrics.indicatorTrackHeight)
                .accessibilityHidden(true)
            Group {
                switch p.unit {
                case .nights: Text("\(have) of \(p.need) nights")
                case .days: Text("\(have) of \(p.need) days")
                }
            }
            .font(StrandFont.captionNumber)
            .foregroundStyle(StrandPalette.textSecondary)
            .fixedSize()
        }
    }
}

extension TrendEmptyCard {
    /// Two readings make a line.
    static let minimumReadings = 2

    /// A daily metric with too few readings to draw.
    /// - Parameters:
    ///   - total: readings in the whole history. More than the range holds means a longer range has a line.
    ///   - overnight: measured during sleep (HRV, resting heart rate), not across the day (Effort).
    static func metric(title: LocalizedStringKey, tint: Color, total: Int, overnight: Bool) -> TrendEmptyCard {
        if total >= minimumReadings {
            return TrendEmptyCard(title: title, headline: "Only one reading in this range",
                                  message: "Pick a longer range to see the trend.", tint: tint)
        }
        return TrendEmptyCard(
            title: title,
            headline: total == 0 ? "No readings yet" : "First reading saved",
            message: overnight
                ? "Wear your strap overnight. Your trend starts after two nights."
                : "Wear your strap during the day. Your trend starts after two days.",
            tint: tint,
            progress: Progress(have: total, need: minimumReadings, unit: overnight ? .nights : .days))
    }
}

/// A placeholder curve. Dotted, so it cannot be read as data.
private struct GhostTrend: Shape {
    func path(in rect: CGRect) -> Path {
        let ys: [CGFloat] = [0.80, 0.55, 0.68, 0.35, 0.48, 0.12]
        let step = rect.width / CGFloat(ys.count - 1)
        var path = Path()
        var last = CGPoint(x: rect.minX, y: rect.minY + ys[0] * rect.height)
        path.move(to: last)
        for (i, y) in ys.enumerated().dropFirst() {
            let next = CGPoint(x: rect.minX + CGFloat(i) * step, y: rect.minY + y * rect.height)
            let mid = (last.x + next.x) / 2
            path.addCurve(to: next, control1: CGPoint(x: mid, y: last.y), control2: CGPoint(x: mid, y: next.y))
            last = next
        }
        return path
    }
}
