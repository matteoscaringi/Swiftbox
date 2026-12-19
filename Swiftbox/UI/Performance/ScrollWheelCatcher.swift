import AppKit
import SwiftUI

/// Hands vertical scrolls over its area to `onScroll` (points, up positive)
/// instead of the window. Clicks, drags and drops pass through.
///
/// AppKit because SwiftUI has no scroll-wheel event for a view that isn't a
/// scroll view; an `NSEvent` local monitor is AppKit's documented way to see them.
struct ScrollWheelCatcher: NSViewRepresentable {
    var onScroll: (CGFloat) -> Void

    /// Creates the AppKit view that watches the scroll wheel.
    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onScroll = onScroll
        return view
    }

    /// Hands the view the latest scroll handler.
    func updateNSView(_ view: CatcherView, context: Context) { view.onScroll = onScroll }

    /// Watches scroll-wheel events over its area without taking clicks.
    final class CatcherView: NSView {
        var onScroll: (CGFloat) -> Void = { _ in }
        private var monitor: Any?

        /// Watches scroll events while the view is in a window, and stops when it leaves.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                    self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                else { return event }
                // A mouse wheel moves in lines; a trackpad in points.
                let verticalDelta =
                    event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12
                guard abs(verticalDelta) > abs(event.scrollingDeltaX) else { return event }
                self.onScroll(verticalDelta)
                return nil
            }
        }

        /// Stops watching when the view goes away.
        override func removeFromSuperview() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            super.removeFromSuperview()
        }

        /// Lets clicks through to the SwiftUI views underneath.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
