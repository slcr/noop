#if os(iOS)
import SwiftUI
import UIKit

public extension View {
    /// Hold for 0.25 s, then drag to read values off a chart. A finger that moves before the hold
    /// lands is left to the enclosing ScrollView. `x` is the touch position in this view's
    /// coordinates, nil when no scrub is running.
    func touchScrub(x: Binding<CGFloat?>, engaged: Binding<Bool>, isEnabled: Bool = true) -> some View {
        modifier(TouchScrubModifier(x: x, engaged: engaged, isEnabled: isEnabled))
    }
}

private let scrubHold: TimeInterval = 0.25
private let scrubSlop: CGFloat = 8

private struct TouchScrubModifier: ViewModifier {
    @Binding var x: CGFloat?
    @Binding var engaged: Bool
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.gesture(ScrubRecognizer(isEnabled: isEnabled, onMove: move, onEnd: end))
        } else {
            content.gesture(legacyGesture, including: isEnabled ? .all : .subviews)
        }
    }

    private func move(to newX: CGFloat?) {
        if !engaged {
            engaged = true
            StrandHaptic.selection.play()
        }
        if let newX { setX(newX) }
    }

    private func end() {
        engaged = false
        setX(nil)
    }

    /// Never animated: an animated context would re-run the chart's draw-on (#104).
    private func setX(_ value: CGFloat?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { x = value }
    }

    /// iOS 17 only. From iOS 18 this sequence claims the touch before the ScrollView can pan.
    private var legacyGesture: some Gesture {
        LongPressGesture(minimumDuration: scrubHold, maximumDistance: scrubSlop)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                move(to: drag?.location.x)
            }
            .onEnded { _ in end() }
    }
}

/// UIKit's long press fails as soon as the finger leaves the slop, which releases the touch to the
/// scroll view, and once it has begun it keeps the scroll view from panning.
@available(iOS 18, *)
private struct ScrubRecognizer: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onMove: (CGFloat?) -> Void
    let onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = scrubHold
        recognizer.allowableMovement = scrubSlop
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}

/// A one-finger pan that only begins when the finger sets off sideways, so a vertical swipe stays
/// with the enclosing ScrollView. A SwiftUI DragGesture claims the touch first and decides later.
@available(iOS 18, *)
struct HorizontalPanRecognizer: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return OverviewHRChart.isHorizontalPan(CGSize(width: velocity.x, height: velocity.y))
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChanged(recognizer.translation(in: recognizer.view).x)
        case .ended, .cancelled, .failed: onEnded()
        default: break
        }
    }
}
#endif
