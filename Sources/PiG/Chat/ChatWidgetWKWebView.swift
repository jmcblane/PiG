import AppKit
import WebKit

// WebKit's internal view consumes scroll events even when the HTML fits its
// viewport. Forward native events before that view receives them, preserving
// trackpad phases/momentum and the transcript's normal user-scroll handling.
final class ChatWidgetWKWebView: WKWebView {
    var contentHeight: CGFloat = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            ChatWidgetScrollMonitor.shared.register(self)
        } else {
            ChatWidgetScrollMonitor.shared.unregister(self)
        }
    }

    func stopMonitoringScroll() {
        ChatWidgetScrollMonitor.shared.unregister(self)
    }

    deinit {
        ChatWidgetScrollMonitor.shared.unregister(self)
    }

    fileprivate func forwardScrollToChat(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor,
              visibleRect.contains(convert(event.locationInWindow, from: nil)),
              abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX),
              contentHeight <= bounds.height + 1,
              let scrollView = superview?.enclosingScrollView,
              let contentView = window.contentView else { return false }

        let point = contentView.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        guard let hit = contentView.hitTest(point), hit === self || hit.isDescendant(of: self) else { return false }
        scrollView.scrollWheel(with: event)
        return true
    }
}

private final class ChatWidgetScrollMonitor {
    static let shared = ChatWidgetScrollMonitor()
    private let views = NSHashTable<ChatWidgetWKWebView>.weakObjects()
    private var monitor: Any?

    func register(_ view: ChatWidgetWKWebView) {
        views.add(view)
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            for candidate in self.views.allObjects {
                if candidate.forwardScrollToChat(event) { return nil }
            }
            return event
        }
    }

    func unregister(_ view: ChatWidgetWKWebView) {
        views.remove(view)
        if views.allObjects.isEmpty, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
