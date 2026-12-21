import SwiftUI

/// The adjustable sibling of `PipBar`: the same row of pips, with a raised knob to drag.
/// The caller's binding decides how values snap. Not on watchOS, which has no use for it.
#if !os(watchOS)
public struct PipSlider: View {
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double
    private let ramp: ScoreRamp
    private let segments: Int
    private let label: String
    private let valueText: String

    /// The value the current drag started from.
    @State private var dragStart: Double?

    private static let pipHeight: CGFloat = 12
    private static let knob = CGSize(width: 14, height: 24)

    /// `step` is what one VoiceOver swipe moves; `label` and `valueText` are read out.
    public init(value: Binding<Double>, in range: ClosedRange<Double>, step: Double, ramp: ScoreRamp,
                segments: Int = 44, label: String, valueText: String) {
        _value = value
        self.range = range; self.step = step; self.ramp = ramp; self.segments = segments
        self.label = label; self.valueText = valueText
    }

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? min(1, max(0, (value - range.lowerBound) / span)) : 0
    }

    public var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - Self.knob.width)
            let x = Self.knob.width / 2 + travel * fraction
            ZStack(alignment: .leading) {
                pips.foregroundStyle(StrandPalette.surfaceInset)
                LinearGradient(gradient: ramp.gradient, startPoint: .leading, endPoint: .trailing)
                    .frame(height: Self.pipHeight)
                    .mask(pips)
                    .mask(alignment: .leading) { Rectangle().frame(width: x) }
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().strokeBorder(ramp.tip, lineWidth: 2))
                    .shadow(color: NoopVisualStyle.shadow.opacity(0.22), radius: 3, y: 1)
                    .frame(width: Self.knob.width, height: Self.knob.height)
                    .offset(x: x - Self.knob.width / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .modifier(SidewaysDrag(onChanged: { dx in
                let start = dragStart ?? value
                if dragStart == nil { dragStart = value }
                let moved = start + Double(dx / travel) * (range.upperBound - range.lowerBound)
                value = min(range.upperBound, max(range.lowerBound, moved))
            }, onEnded: { dragStart = nil }))
        }
        .frame(height: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(valueText))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }

    private var pips: some View {
        HStack(spacing: max(2, Self.pipHeight * 0.28)) {
            ForEach(0..<max(1, segments), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            }
        }
        .frame(height: Self.pipHeight)
    }
}

/// A sideways drag that leaves vertical swipes to the page. From iOS 18 the pan only begins when the
/// finger sets off sideways; earlier systems and the Mac use a plain drag.
private struct SidewaysDrag: ViewModifier {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18, *) {
            content.gesture(HorizontalPanRecognizer(onChanged: onChanged, onEnded: onEnded))
        } else {
            content.gesture(drag(minimum: 10))
        }
        #else
        content.gesture(drag(minimum: 1))
        #endif
    }

    private func drag(minimum: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: minimum)
            .onChanged { onChanged($0.translation.width) }
            .onEnded { _ in onEnded() }
    }
}

#Preview("PipSlider") {
    PipSlider(value: .constant(56), in: 40...100, step: 1, ramp: .restingHeart,
              label: "Resting heart rate", valueText: "56 bpm")
        .padding()
}
#endif
