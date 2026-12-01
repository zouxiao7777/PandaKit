import AppKit
import WebKit

/// AppKit delivers standalone Command presses even when WebKit has no focused element.
final class PreviewModeShortcut {
    private var monitor: Any?
    private var resignation: NSObjectProtocol?

    init(window: NSWindow, web: WKWebView) {
        func send(_ held: Bool, alone: Bool, time: TimeInterval) {
            guard !web.isHiddenOrHasHiddenAncestor else { return }
            let point = web.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            let event: [String: Any] = [
                "held": held, "standalone": alone, "time": time * 1000,
                "x": point.x - web.bounds.minX, "y": web.isFlipped ? point.y - web.bounds.minY : web.bounds.maxY - point.y
            ]
            web.callAsyncJavaScript("window.pandaKitPreviewModifier?.(event)", arguments: ["event":event], in:nil, in:.page, completionHandler:nil)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.flagsChanged,.keyDown]) { event in
            guard window.isKeyWindow else { return event }
            let flags = event.modifierFlags
            if event.type == .flagsChanged || flags.contains(.command) {
                let command = event.type == .flagsChanged && (event.keyCode == 54 || event.keyCode == 55)
                send(flags.contains(.command), alone:command && flags.intersection([.control,.option,.shift]).isEmpty, time:event.timestamp)
            }
            return event
        }
        resignation = NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification, object:window, queue:.main) { _ in
            send(false, alone:false, time:ProcessInfo.processInfo.systemUptime)
        }
    }
    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resignation { NotificationCenter.default.removeObserver(resignation) }
    }
}
