import AppKit
import WebKit

extension PandaKitWindow {
    /// DOM wheel events lose the AppKit scroll phases that distinguish two-finger
    /// gestures (including momentum) from mouse wheels, even high-resolution ones.
    func configurePreviewScroll(_ web: WKWebView) {
        let script = """
        window.pandaKitPreviewScroll = (x, y, dx, dy, pan, shiftKey, altKey, ctrlKey, metaKey, gestureID) => {
          const clientX = x * innerWidth, clientY = y * innerHeight;
          const target = document.elementFromPoint(clientX, clientY);
          if (!target?.closest('[data-preview-scroll]') || target.closest('button, input, select')) return;
          const wheel = new WheelEvent('wheel', {bubbles: true, cancelable: true, clientX, clientY,
            deltaX: dx, deltaY: dy, shiftKey, altKey, ctrlKey, metaKey});
          Object.defineProperty(wheel, 'pandaKitPan', {value: pan});
          Object.defineProperty(wheel, 'pandaKitGestureID', {value: gestureID});
          target.dispatchEvent(wheel);
        };
        """
        web.configuration.userContentController.addUserScript(WKUserScript(source: script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        var gestureID = 0
        onPreviewScroll = { [weak web] event in
            // The begin event may have zero delta. Momentum belongs to the same gesture.
            if event.phase.contains(.began) { gestureID += 1 }
            guard let web, !web.isHiddenOrHasHiddenAncestor, web.bounds.width > 0, web.bounds.height > 0 else { return }
            let point = web.convert(event.locationInWindow, from: nil)
            guard web.bounds.contains(point), event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 else { return }
            let x = (point.x - web.bounds.minX) / web.bounds.width
            let fractionY = (point.y - web.bounds.minY) / web.bounds.height
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 16
            let pan = event.hasPreciseScrollingDeltas && (!event.phase.isEmpty || !event.momentumPhase.isEmpty)
                && !event.modifierFlags.contains(.control)
            web.callAsyncJavaScript("window.pandaKitPreviewScroll?.(x, y, dx, dy, pan, shiftKey, altKey, ctrlKey, metaKey, gestureID)", arguments: [
                "x": x, "y": web.isFlipped ? fractionY : 1 - fractionY,
                "dx": -event.scrollingDeltaX * scale, "dy": -event.scrollingDeltaY * scale, "pan": pan,
                "shiftKey": event.modifierFlags.contains(.shift), "altKey": event.modifierFlags.contains(.option),
                "ctrlKey": event.modifierFlags.contains(.control), "metaKey": event.modifierFlags.contains(.command),
                "gestureID": gestureID
            ], in: nil, in: .page, completionHandler: nil)
        }
    }
}
