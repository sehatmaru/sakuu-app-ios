import SwiftUI

/// Moves a scroll view in the same frames as an animated layout change, so what is under the finger stays there while
/// content above it closes. `ScrollPosition` animates on its own clock and would drift.
@MainActor
final class ScrollShift {
    fileprivate weak var scrollView: UIScrollView?

    /// How far the page is scrolled, 0 at the top.
    var offset: CGFloat {
        scrollView.map { max($0.contentOffset.y + $0.adjustedContentInset.top, 0) } ?? 0
    }

    /// How far it can still go, 0 at the end.
    var rest: CGFloat {
        scrollView.map { max($0.contentSize.height + $0.adjustedContentInset.bottom - $0.bounds.height - $0.contentOffset.y, 0) } ?? 0
    }
}

extension View {
    /// On the content of a scroll view. Every point added to `total` scrolls the page one point back towards the top.
    func scrollShift(_ shift: ScrollShift, total: CGFloat) -> some View {
        modifier(ScrollShiftModifier(shift: shift, animatableData: total))
    }
}

private struct ScrollShiftModifier: ViewModifier, Animatable {
    let shift: ScrollShift
    var animatableData: CGFloat

    func body(content: Content) -> some View {
        content.background { ScrollShiftProbe(shift: shift, total: animatableData) }
    }
}

private struct ScrollShiftProbe: UIViewRepresentable {
    let shift: ScrollShift
    let total: CGFloat

    final class Probe: UIView {
        var shift: ScrollShift?
        var applied: CGFloat = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view = superview
            while let next = view, !(next is UIScrollView) { view = next.superview }
            shift?.scrollView = view as? UIScrollView
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.shift = shift
        probe.applied = total
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        let step = total - probe.applied
        probe.applied = total
        guard step != 0, let scrollView = shift.scrollView else { return }
        scrollView.contentOffset.y -= step
    }
}
