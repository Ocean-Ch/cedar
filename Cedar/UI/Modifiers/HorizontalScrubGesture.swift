#if os(iOS)
import SwiftUI
import UIKit

// MARK: - HorizontalScrubGesture
// Touch stand-in for pointer hover on charts that live inside a vertical
// ScrollView. A plain SwiftUI DragGesture there either steals the page's
// scroll (`.gesture`) or scrubs while the page scrolls (`.simultaneousGesture`).
// This pan only begins when the finger's first movement is mostly sideways,
// so a vertical swipe that starts on the chart still scrolls the page and a
// sideways drag scrubs it, the way the Stocks app's chart behaves.

struct HorizontalScrubGesture: UIGestureRecognizerRepresentable {
    /// Finger position in the attached view's local coordinates.
    var onChanged: (CGPoint) -> Void
    var onEnded: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            onChanged(context.converter.localLocation)
        case .ended, .cancelled, .failed:
            onEnded()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
#endif
