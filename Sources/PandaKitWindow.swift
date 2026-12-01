import AppKit

final class PandaKitWindow: NSWindow {
    private var restoreFrame: NSRect?
    private var consumedTitleClick = false
    var onPreviewScroll: ((NSEvent) -> Void)?

    convenience init(size: NSSize, minimum: NSSize) {
        self.init(contentRect: NSRect(origin: .zero, size: size),
                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                  backing: .buffered, defer: false)
        contentMinSize = minimum
        isReleasedWhenClosed = false
    }

    func positionOnOpen(maximized: Bool) {
        collectionBehavior.insert(.fullScreenNone)
        let pointer = NSEvent.mouseLocation
        guard let display = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else {
            center()
            return
        }
        let available = display.visibleFrame
        let width = min(frame.width, available.width * 0.9)
        let height = min(frame.height, available.height * 0.9)
        let normal = NSRect(x: available.midX - width / 2, y: available.midY - height / 2,
                              width: width, height: height)
        restoreFrame = maximized ? normal : nil
        setFrame(maximized ? available : normal, display: false)
    }

    override func zoom(_ sender: Any?) {
        guard let screen, !styleMask.contains(.fullScreen), attachedSheet == nil else { return }
        let available = screen.visibleFrame
        // AppKit can leave a one-point gap above the Dock when the window becomes visible.
        let fillsScreen = abs(frame.minX - available.minX) <= 1 && abs(frame.maxX - available.maxX) <= 1
            && abs(frame.minY - available.minY) <= 1 && abs(frame.maxY - available.maxY) <= 1
        if fillsScreen, let previous = restoreFrame {
            setFrame(constrainFrameRect(previous, to: screen), display: true)
            restoreFrame = nil
        } else {
            restoreFrame = frame
            setFrame(available, display: true)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, attachedSheet == nil { onPreviewScroll?(event) }
        if event.type == .leftMouseDown {
            consumedTitleClick = false
            let point = event.locationInWindow
            if event.clickCount == 2, point.y >= contentLayoutRect.maxY,
               !styleMask.contains(.fullScreen), attachedSheet == nil {
                let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
                if !buttons.compactMap({ standardWindowButton($0) }).contains(where: {
                    $0.bounds.contains($0.convert(point, from: nil))
                }) {
                    consumedTitleClick = true
                    zoom(nil)
                    return
                }
            }
        } else if consumedTitleClick && event.type == .leftMouseUp {
            consumedTitleClick = false
            return
        }
        super.sendEvent(event)
    }

    // Pin the form at the top and leave extra space below it as the user resizes.
    func showForm(_ stack: NSStackView) {
        guard let container = contentView else { return }
        for previous in container.subviews { previous.removeFromSuperview() }
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor)
        ])
    }
}
