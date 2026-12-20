// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsDragGesture.swift
#if os(iOS)
import SwiftUI
import UIKit

/// The drag's long press and immediate grip pan on iOS (`ListsBrowsingView`), which only UIKit can give the tree
/// (spike #145, approach B2): one `UILongPressGestureRecognizer` of 0.4 s and one immediate grip `UIPanGestureRecognizer`
/// on the `UIScrollView` behind the tree's `ScrollView`, found from a plain view placed as the tree's background by
/// walking up its superviews. SwiftUI's own long press sequenced before a drag took the touch from the scroll view, and
/// the tree scrolled on neither axis; these recognizers and the scroll view's pan share the touch through UIKit's
/// delegates: a finger that moves 10 pt before 0.4 s fails the long press and scrolls, and once a row lifts the pan
/// cannot, so the tree does not slide under a drag. A location in the background view is a location in the tree's own
/// coordinates, the space the rows report their frames in.
///
/// Enabled in edit mode only, where the rows' context menus are off, so that outside it the long press is the menu's
/// (the controller's ruling on #148). The touch it is handed is its own unless it lands in a text field, whose long
/// press is the caret's loupe. While a row is lifted and the finger is within 60 pt of the top or the bottom of the
/// scroll view, the tree scrolls toward it, up to 12 pt a frame. Left out on macOS, where the pointer drags at any time
/// (`ListsBrowsingView`), and on watchOS, where the tree has no drag.
struct ListsDragGesture: UIViewRepresentable {
    private let isEnabled: Bool
    private let isRowLifted: Bool
    private let canStartImmediateDrag: ((CGPoint) -> Bool)?
    private let onPhase: (ListsBrowsingDrag.Phase) -> Void

    /// A recognizer enabled or not, scrolling near the edges while the tree says a row is lifted, which hands each
    /// stage of the press to the tree. When `canStartImmediateDrag` is provided, a pan starting where it returns true
    /// (such as a row's grip target) lifts the row immediately without waiting for the 0.4 s long press.
    init(
        isEnabled: Bool,
        isRowLifted: Bool,
        canStartImmediateDrag: ((CGPoint) -> Bool)? = nil,
        onPhase: @escaping (ListsBrowsingDrag.Phase) -> Void
    ) {
        self.isEnabled = isEnabled
        self.isRowLifted = isRowLifted
        self.canStartImmediateDrag = canStartImmediateDrag
        self.onPhase = onPhase
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ScrollViewFinder {
        let finder = ScrollViewFinder()
        // The view only places the recognizer and measures the finger; the rows under it take the touches.
        finder.isUserInteractionEnabled = false
        finder.coordinator = context.coordinator
        context.coordinator.finder = finder
        return finder
    }

    func updateUIView(_ finder: ScrollViewFinder, context: Context) {
        context.coordinator.onPhase = onPhase
        context.coordinator.canStartImmediateDrag = canStartImmediateDrag
        context.coordinator.recognizer.isEnabled = isEnabled
        context.coordinator.gripPan.isEnabled = isEnabled && canStartImmediateDrag != nil
        context.coordinator.scrollsNearTheEdges(isRowLifted)
        finder.attachIfNeeded()
    }

    static func dismantleUIView(_ finder: ScrollViewFinder, coordinator: Coordinator) {
        coordinator.scrollsNearTheEdges(false)
        coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
        coordinator.gripPan.view?.removeGestureRecognizer(coordinator.gripPan)
    }

    /// The recognizers' target and delegate, which hands each stage of the long press or immediate grip pan to the
    /// tree, cancels competing button-press recognizers once a row lifts so release never fires tap-to-rename, and
    /// scrolls near the edges while a row is lifted.
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private struct WeakRecognizer {
            weak var value: UIGestureRecognizer?
        }

        var onPhase: (ListsBrowsingDrag.Phase) -> Void = { _ in }
        var canStartImmediateDrag: ((CGPoint) -> Bool)?
        weak var finder: UIView?
        private var autoScroll: CADisplayLink?
        private var gripStartPoint: CGPoint?
        private weak var activeRecognizer: UIGestureRecognizer?
        private var simultaneousRecognizers: [WeakRecognizer] = []

        private(set) lazy var recognizer: UILongPressGestureRecognizer = {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(recognizerChanged(_:)))
            recognizer.minimumPressDuration = 0.4 // westron-lint: allow UIKit long-press hold threshold before drag lifts
            recognizer.cancelsTouchesInView = true
            recognizer.delegate = self
            return recognizer
        }()

        private(set) lazy var gripPan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(gripPanChanged(_:)))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            pan.delegate = self
            return pan
        }()

        @objc private func recognizerChanged(_ recognizer: UILongPressGestureRecognizer) {
            guard let finder else { return }
            switch recognizer.state {
            case .began:
                cancelSimultaneousRecognizers()
                activeRecognizer = recognizer
                gripStartPoint = nil
                onPhase(.began(recognizer.location(in: finder)))
            case .changed:
                guard activeRecognizer === recognizer else { return }
                onPhase(.changed(recognizer.location(in: finder)))
            case .ended:
                guard activeRecognizer === recognizer else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.ended)
            case .cancelled, .failed:
                guard activeRecognizer === recognizer else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.cancelled)
            case .possible:
                break
            @unknown default:
                break
            }
        }

        @objc private func gripPanChanged(_ pan: UIPanGestureRecognizer) {
            guard let finder else { return }
            let current = pan.location(in: finder)
            switch pan.state {
            case .began:
                cancelSimultaneousRecognizers()
                activeRecognizer = pan
                let translation = pan.translation(in: finder)
                let start = gripStartPoint ?? CGPoint(x: current.x - translation.x, y: current.y - translation.y)
                gripStartPoint = nil
                onPhase(.began(start))
                onPhase(.changed(current))
            case .changed:
                guard activeRecognizer === pan else { return }
                onPhase(.changed(current))
            case .ended:
                guard activeRecognizer === pan else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.ended)
            case .cancelled, .failed:
                gripStartPoint = nil
                guard activeRecognizer === pan else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.cancelled)
            case .possible:
                break
            @unknown default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if current is UITextInput { return false }
                view = current.superview
            }
            if gestureRecognizer === gripPan {
                guard let finder, let canStartImmediateDrag else { return false }
                let point = touch.location(in: finder)
                guard canStartImmediateDrag(point) else { return false }
                gripStartPoint = point
                return true
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === gripPan,
               !(otherGestureRecognizer is UIScreenEdgePanGestureRecognizer),
               let scrollView = gripPan.view as? UIScrollView,
               otherGestureRecognizer === scrollView.panGestureRecognizer || otherGestureRecognizer is UIPanGestureRecognizer
            {
                return true
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Keep our own long press and immediate grip pan mutually exclusive.
            if (gestureRecognizer === recognizer && otherGestureRecognizer === gripPan)
                || (gestureRecognizer === gripPan && otherGestureRecognizer === recognizer)
            {
                return false
            }
            // Never run simultaneously with scroll-view or edge-pan recognizers so scrolling and dragging stay distinct.
            if let scrollView = gestureRecognizer.view as? UIScrollView,
               otherGestureRecognizer === scrollView.panGestureRecognizer
            {
                return false
            }
            if otherGestureRecognizer is UIPanGestureRecognizer
                || otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
            {
                return false
            }
            // Allow simultaneous tracking with SwiftUI's Button/ListRow press recognizer so our drag can recognize,
            // then cancel it the moment a row lifts so releasing never fires tap-to-rename.
            recordSimultaneous(otherGestureRecognizer)
            return true
        }

        private func recordSimultaneous(_ other: UIGestureRecognizer) {
            simultaneousRecognizers.removeAll { $0.value == nil }
            if !simultaneousRecognizers.contains(where: { $0.value === other }) {
                simultaneousRecognizers.append(WeakRecognizer(value: other))
            }
        }

        private func cancelSimultaneousRecognizers() {
            for box in simultaneousRecognizers {
                guard let other = box.value, other.isEnabled else { continue }
                other.isEnabled = false
                other.isEnabled = true
            }
            simultaneousRecognizers.removeAll()
        }

        /// Starts the scroll near the edges when a row is lifted, and stops it when none is, from the tree's drag and
        /// not the press, so that a press over no row scrolls nothing.
        func scrollsNearTheEdges(_ isRowLifted: Bool) {
            if isRowLifted, autoScroll == nil {
                let link = CADisplayLink(target: self, selector: #selector(autoScrollTick))
                link.add(to: .main, forMode: .common)
                autoScroll = link
            } else if !isRowLifted {
                autoScroll?.invalidate()
                autoScroll = nil
            }
        }

        /// One frame of the scroll toward the edge the finger is near, faster the nearer it is, and a `changed` after
        /// it, so that the slot follows the rows moving under a finger that stands still.
        @objc private func autoScrollTick() {
            guard let active = activeRecognizer,
                  let scrollView = active.view as? UIScrollView, let finder,
                  active.state == .began || active.state == .changed
            else { return }
            let finger = active.location(in: scrollView.superview)
            let top = scrollView.frame.minY + scrollView.adjustedContentInset.top
            let bottom = scrollView.frame.maxY - scrollView.adjustedContentInset.bottom
            let zone: CGFloat = 60 // westron-lint: allow UIKit scroll-edge auto-scroll activation zone in points
            let nearness = if finger.y < top + zone {
                -(top + zone - finger.y) / zone
            } else if finger.y > bottom - zone {
                (finger.y - (bottom - zone)) / zone
            } else {
                CGFloat(0)
            }
            guard nearness != 0 else { return }
            let highest = -scrollView.adjustedContentInset.top
            let lowest = max(
                highest,
                scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
            )
            let maxStep: CGFloat = 12 // westron-lint: allow UIKit CADisplayLink max per-frame auto-scroll step in points
            let offset = min(max(scrollView.contentOffset.y + min(max(nearness, -1), 1) * maxStep, highest), lowest)
            guard offset != scrollView.contentOffset.y else { return }
            scrollView.contentOffset.y = offset
            onPhase(.changed(active.location(in: finder)))
        }
    }

    /// The plain view placed as the tree's background, which finds the scroll view above it once it is in a window and
    /// puts the recognizers on it. It depends on SwiftUI building a `ScrollView` as a `UIScrollView` above its content,
    /// which iOS 26.3 does as `HostingScrollView` (spike #145); iOS 18's `UIGestureRecognizerRepresentable` is the
    /// official route, and iOS 17 needs this one.
    final class ScrollViewFinder: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard window != nil, let coordinator, let scrollView = enclosingScrollView else { return }
            if coordinator.recognizer.view !== scrollView {
                coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
                scrollView.addGestureRecognizer(coordinator.recognizer)
            }
            if coordinator.gripPan.view !== scrollView {
                coordinator.gripPan.view?.removeGestureRecognizer(coordinator.gripPan)
                scrollView.addGestureRecognizer(coordinator.gripPan)
            }
        }
    }
}
#endif
