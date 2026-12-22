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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The part of the HRV ramp that stands out on the card: its deeper half in light, its brighter half in dark.
    static func ink(_ scheme: ColorScheme) -> (gradient: Gradient, tip: Color) {
        let ramp = ScoreRamp.hrv.colors
        let colors = Array(scheme == .dark ? ramp.dropLast() : ramp.dropFirst())
        return (Gradient(colors: colors), colors[colors.count - 1])
    }

    /// Uses the same cleaning as the score, so the coloured dots are exactly the beats it counted.
    /// `arrivals` are the seconds at which the beats came in. Where the strap skipped some, the trace moves on to
    /// the present, so it keeps pace with the countdown.
    static func beats(from rr: [Int], arrivals: [Double] = []) -> [Beat] {
        let raw = rr.map(Double.init)
        let used = Set(HRVAnalyzer.cleanRRGapAware(raw).sourceIndex)
        var time = 0.0
        return raw.enumerated().map { index, gap in
            time += gap / 1000
            if index < arrivals.count, arrivals[index] - time > 1.5 { time = arrivals[index] }
            return Beat(time: time, gapMs: gap, isUsed: used.contains(index))
        }
    }

    /// Half the height of the plot, in ms. It has a floor, so a steady heart looks steady
    /// and is never zoomed in until it looks lively.
    static func halfRange(_ gaps: [Double], center: Double) -> Double {
        max(120, (gaps.map { abs($0 - center) }.max() ?? 0) * 1.1)
    }

    var body: some View {
        let gaps = beats.filter(\.isUsed).map(\.gapMs)
        let center = gaps.isEmpty ? 0 : gaps.reduce(0, +) / Double(gaps.count)
        HRVBeatCanvas(beats: beats, duration: duration, isLive: isLive, hue: Self.ink(scheme),
                      shown: Double(beats.count), center: center, half: Self.halfRange(gaps, center: center))
            // A new beat glides in and the scale follows it, instead of the whole line jumping. The first beat
            // sets the scale at once.
            .animation(isLive && beats.count > 1 && !reduceMotion ? .easeOut(duration: 0.45) : nil, value: beats.count)
            .accessibilityHidden(true)
    }
}

private struct HRVBeatCanvas: View, Animatable {
    let beats: [HRVBeatTrace.Beat]
    let duration: Double
    let isLive: Bool
    let hue: (gradient: Gradient, tip: Color)
    /// How many beats are drawn. Between two whole numbers the newest one is still on its way.
    var shown: Double
    /// The gap on the middle line and half the height of the plot, in ms.
    var center: Double
    var half: Double

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(shown, .init(center, half)) }
        set { (shown, center, half) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 6
            let middle = size.height / 2
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: middle))
            baseline.addLine(to: CGPoint(x: size.width, y: middle))
            context.stroke(baseline, with: .color(StrandPalette.textTertiary.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 1, dash: [2, 5]))

            guard beats.contains(where: \.isUsed), duration > 0, half > 0 else { return }
            func place(_ beat: HRVBeatTrace.Beat) -> CGPoint {
                let x = min(1, beat.time / duration)
                let y = max(-1, min(1, (beat.gapMs - center) / half))
                return CGPoint(x: inset + (size.width - 2 * inset) * x,
                               y: middle - (middle - inset) * y)
            }
            /// The newest beats travel from the one before them to their own place.
            func point(_ index: Int) -> CGPoint {
                let end = place(beats[index])
                let progress = max(0, min(1, shown - Double(index)))
                guard index > 0, progress < 1 else { return end }
                let start = place(beats[index - 1])
                return CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
            }

            var line = Path(), area = Path(), dots = Path(), dropped = Path()
            var previous: CGPoint?, tip: CGPoint?
            for (index, beat) in beats.enumerated() where Double(index) < shown {
                let p = point(index)
                tip = p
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

            if isLive, let p = tip {
                func disc(_ radius: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
                }
                context.fill(disc(11), with: .color(hue.tip.opacity(0.2)))
                context.fill(disc(5), with: .color(hue.tip))
            }
        }
    }
}
