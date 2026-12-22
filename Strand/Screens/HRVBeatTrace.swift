import SwiftUI
import StrandDesign
import StrandAnalytics

/// Every heartbeat of an HRV reading as a dot, placed by the gap to the beat before it.
/// Steady gaps give a flat line; the more they vary, the more the trace bounces, which is what HRV measures.
struct HRVBeatTrace: View {
    struct Beat: Equatable {
        /// Seconds of heartbeat time since the reading began.
        let time: Double
        let gapMs: Double
        /// False for a beat the cleaning dropped. It is drawn grey and never joined to the trace.
        let isUsed: Bool
    }

    let beats: [Beat]
    /// Seconds the full width stands for.
    let duration: Double
    var isLive = false
    @Environment(\.colorScheme) private var scheme

    /// The part of the HRV ramp that stands out on the card: its deeper half in light, its brighter half in dark.
    static func ink(_ scheme: ColorScheme) -> (gradient: Gradient, tip: Color) {
        let ramp = ScoreRamp.hrv.colors
        let colors = Array(scheme == .dark ? ramp.dropLast() : ramp.dropFirst())
        return (Gradient(colors: colors), colors[colors.count - 1])
    }

    /// Uses the same cleaning as the score, so the coloured dots are exactly the beats it counted.
    static func beats(from rr: [Int]) -> [Beat] {
        let raw = rr.map(Double.init)
        let used = Set(HRVAnalyzer.cleanRRGapAware(raw).sourceIndex)
        var time = 0.0
        return raw.enumerated().map { index, gap in
            time += gap / 1000
            return Beat(time: time, gapMs: gap, isUsed: used.contains(index))
        }
    }

    /// Half the height of the plot, in ms. It has a floor, so a steady heart looks steady
    /// and is never zoomed in until it looks lively.
    static func halfRange(_ gaps: [Double], center: Double) -> Double {
        max(120, (gaps.map { abs($0 - center) }.max() ?? 0) * 1.1)
    }

    var body: some View {
        let hue = Self.ink(scheme)
        Canvas { context, size in
            let inset: CGFloat = 6
            let middle = size.height / 2
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: middle))
            baseline.addLine(to: CGPoint(x: size.width, y: middle))
            context.stroke(baseline, with: .color(StrandPalette.textTertiary.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 1, dash: [2, 5]))

            let gaps = beats.filter(\.isUsed).map(\.gapMs)
            guard !gaps.isEmpty, duration > 0 else { return }
            let center = gaps.reduce(0, +) / Double(gaps.count)
            let half = Self.halfRange(gaps, center: center)
            func point(_ beat: Beat) -> CGPoint {
                let x = min(1, beat.time / duration)
                let y = max(-1, min(1, (beat.gapMs - center) / half))
                return CGPoint(x: inset + (size.width - 2 * inset) * x,
                               y: middle - (middle - inset) * y)
            }

            var line = Path(), area = Path(), dots = Path(), dropped = Path()
            var previous: CGPoint?
            for beat in beats {
                let p = point(beat)
                let dot = CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)
                guard beat.isUsed else {
                    dropped.addEllipse(in: dot)
                    previous = nil
                    continue
                }
                if let previous {
                    line.move(to: previous)
                    line.addLine(to: p)
                    area.move(to: CGPoint(x: previous.x, y: middle))
                    area.addLine(to: previous)
                    area.addLine(to: p)
                    area.addLine(to: CGPoint(x: p.x, y: middle))
                    area.closeSubpath()
                }
                dots.addEllipse(in: dot)
                previous = p
            }
            let ink = GraphicsContext.Shading.linearGradient(
                hue.gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            var wash = context
            wash.opacity = 0.16
            wash.fill(area, with: ink)
            context.stroke(line, with: ink, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
            context.fill(dots, with: ink)
            context.fill(dropped, with: .color(StrandPalette.textTertiary.opacity(0.7)))

            if isLive, let last = beats.last {
                let p = point(last)
                func disc(_ radius: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
                }
                context.fill(disc(11), with: .color(hue.tip.opacity(0.2)))
                context.fill(disc(5), with: .color(hue.tip))
            }
        }
        .accessibilityHidden(true)
    }
}
