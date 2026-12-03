import AppKit

struct StudioWindow: Equatable {
    let pid: pid_t
    let id: CGWindowID
    let bounds: CGRect
    let level: Int
    let sendDialog: Bool

    static func front() -> StudioWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, isStudio(app) else { return nil }
        return visible(for: app.processIdentifier)
    }

    static func visible(for pid: pid_t) -> StudioWindow? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        lazy var task = PrintTaskWindow.visible(in: pid)
        for win in windows where win[kCGWindowOwnerPID as String] as? pid_t == pid {
            guard let level = win[kCGWindowLayer as String] as? Int,
                  level == NSWindow.Level.normal.rawValue || level == NSWindow.Level.modalPanel.rawValue,
                  let id = win[kCGWindowNumber as String] as? CGWindowID,
                  let dict = win[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            let title = win[kCGWindowName as String] as? String ?? ""
            let isTask = PrintTaskWindow.isTaskTitle(title) || (title.isEmpty && task?.matches(bounds) == true)
            guard isTask || level == NSWindow.Level.normal.rawValue else { return nil }
            guard bounds.width >= 640, bounds.height >= 420 else { return nil }
            return StudioWindow(pid: pid, id: id, bounds: bounds, level: level, sendDialog: isTask)
        }
        return nil
    }
}

private final class ToolPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ToolbarGrip: NSButton {
    var move: ((NSPoint) -> Void)?
    var didMove: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window else { return }
        let start = NSEvent.mouseLocation
        let origin = panel.frame.origin
        var dragged = false
        while let next = panel.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let cursor = NSEvent.mouseLocation
            let dx = cursor.x - start.x, dy = cursor.y - start.y
            if !dragged && hypot(dx, dy) > 4 { dragged = true }
            if dragged { move?(NSPoint(x: origin.x + dx, y: origin.y + dy)) }
            if next.type == .leftMouseUp {
                if dragged { didMove?() } else { performClick(nil) }
                break
            }
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

private final class ToolButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.09).cgColor
    }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
}

final class FloatingTools: NSObject {
    private let panel = ToolPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let background = NSVisualEffectView()
    private let check = ToolButton()
    private var mainTools: [Tool] { Tool.Group.allCases.flatMap(\.tools).filter { $0 != .check } }
    private let grip = ToolbarGrip()
    private let fold = ToolButton()
    private let separator = NSBox()
    private let groupSeparator = NSBox()
    private var tools = [ToolButton]()
    private var timer: Timer?
    private var shown: StudioWindow?
    private var english = false
    private var mainToolbarEnabled = true
    private var autoSaveMinutes: Double?
    var projectAutoSaveMinutes: ((pid_t) -> Double?)?
    private var collapsed = UserDefaults.standard.bool(forKey: "toolbarCollapsed")
    // Fractions of the host window, measured from its top left.
    private var anchor: NSPoint? {
        didSet {
            if let anchor { UserDefaults.standard.set([anchor.x, anchor.y], forKey: "toolbarAnchor") }
        }
    }
    private let run: (Tool, StudioWindow) -> Void

    init(run: @escaping (Tool, StudioWindow) -> Void) {
        self.run = run
        if let saved = UserDefaults.standard.array(forKey: "toolbarAnchor") as? [Double],
           saved.count == 2, saved.allSatisfy({ (0...1).contains($0) }) {
            anchor = NSPoint(x: saved[0], y: saved[1])
        }
        super.init()
        panel.title = "PandaKit"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 9
        background.layer?.masksToBounds = true
        panel.contentView = background
        grip.title = "PandaKit"
        grip.image = pandaKitMark(side: 19)
        grip.imagePosition = .imageOnly
        grip.isBordered = false
        grip.target = self
        grip.action = #selector(toggle)
        grip.move = { [weak self] point in self?.move(to: point) }
        grip.didMove = { [weak self] in self?.rememberPosition() }
        background.addSubview(grip)
        separator.boxType = .separator
        background.addSubview(separator)
        groupSeparator.boxType = .separator
        background.addSubview(groupSeparator)
        for tool in mainTools {
            let button = ToolButton()
            button.identifier = NSUserInterfaceItemIdentifier(tool.rawValue)
            button.image = icon(tool.symbol, size: 14)
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.font = .systemFont(ofSize: 11, weight: .medium)
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.cornerRadius = 5
            button.target = self
            button.action = #selector(choose(_:))
            tools.append(button)
            background.addSubview(button)
        }
        check.identifier = NSUserInterfaceItemIdentifier(Tool.check.rawValue)
        check.image = pandaKitMark(side: 19)
        check.imagePosition = .imageLeading
        check.imageHugsTitle = true
        check.alignment = .center
        check.isBordered = false
        check.target = self
        check.action = #selector(choose(_:))
        background.addSubview(check)
        fold.isBordered = false
        fold.imagePosition = .imageOnly
        fold.wantsLayer = true
        fold.layer?.cornerRadius = 6
        fold.target = self
        fold.action = #selector(toggle)
        background.addSubview(fold)
    }

    private func icon(_ name: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    }

    private func updateLabels() {
        for (button, tool) in zip(tools, mainTools) {
            button.title = tool.toolbarTitle(english: english, autoSaveMinutes: autoSaveMinutes)
            button.toolTip = tool.toolbarHelp(english: english)
            button.setAccessibilityLabel(button.title)
        }
    }

    func update(enabled: Bool, english: Bool) {
        mainToolbarEnabled = enabled
        self.english = english
        check.title = english ? "Check colors" : "核对配色"
        check.toolTip = Tool.check.toolbarHelp(english: english)
        check.setAccessibilityLabel(check.title)
        updateLabels()
        grip.toolTip = english ? "Drag to move. Click to collapse or expand." : "拖动可移动工具条，点击可收起或展开"
        grip.setAccessibilityLabel(english ? "PandaKit toolbar handle" : "PandaKit 工具条把手")
        sync(force: true)
        if timer == nil {
            let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in self?.sync() }
            timer.tolerance = 0.08
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private var size: NSSize {
        let widths = tools.reduce(CGFloat.zero) { $0 + ceil($1.fittingSize.width) + 14 }
        return NSSize(width: collapsed ? 50 : 68 + widths, height: 34)
    }

    private func layout() {
        grip.frame = NSRect(x: 3, y: 3, width: 25, height: 28)
        var x: CGFloat = 36
        groupSeparator.isHidden = collapsed
        for button in tools {
            if button.identifier?.rawValue == Tool.autosave.rawValue {
                groupSeparator.frame = NSRect(x: x + 3, y: 9, width: 1, height: 16)
                x += 8
            }
            button.isHidden = collapsed
            button.layer?.backgroundColor = nil
            let width = ceil(button.fittingSize.width) + 14
            button.frame = NSRect(x: x, y: 3, width: width, height: 28)
            x += width
        }
        separator.isHidden = collapsed
        separator.frame = NSRect(x: 31, y: 9, width: 1, height: 16)
        fold.frame = NSRect(x: size.width - 22, y: 3, width: 19, height: 28)
        fold.image = icon(collapsed ? "chevron.right" : "chevron.left", size: 10)
        let label = collapsed ? (english ? "Expand toolbar" : "展开工具条") : (english ? "Collapse toolbar" : "收起工具条")
        fold.toolTip = label
        fold.setAccessibilityLabel(label)
    }

    private func hostFrame(_ window: StudioWindow) -> NSRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return NSRect(x: window.bounds.minX, y: top - window.bounds.maxY, width: window.bounds.width, height: window.bounds.height)
    }

    private func clamped(_ origin: NSPoint, to host: NSRect) -> NSPoint {
        NSPoint(x: min(max(origin.x, host.minX + 5), host.maxX - size.width - 5),
                y: min(max(origin.y, host.minY + 5), host.maxY - size.height - 5))
    }

    private func move(to point: NSPoint) {
        guard let window = shown else { return }
        panel.setFrameOrigin(clamped(point, to: hostFrame(window)))
    }

    private func rememberPosition() {
        guard let window = shown else { return }
        let host = hostFrame(window)
        anchor = NSPoint(x: (panel.frame.minX - host.minX) / host.width,
                         y: (host.maxY - panel.frame.maxY) / host.height)
    }

    private func sync(force: Bool = false) {
        guard let window = StudioWindow.front(), window.sendDialog || mainToolbarEnabled else {
            if panel.isVisible { panel.orderOut(nil) }
            shown = nil
            return
        }
        let minutes = projectAutoSaveMinutes?(window.pid)
        let intervalChanged = minutes != autoSaveMinutes
        if intervalChanged {
            autoSaveMinutes = minutes
            updateLabels()
        }
        guard force || intervalChanged || shown != window || !panel.isVisible else { return }
        shown = window
        let host = hostFrame(window)
        // Studio initially presents Send Print Job at the modal panel level.
        panel.level = NSWindow.Level(rawValue: max(NSWindow.Level.floating.rawValue, window.level + 1))
        for view in background.subviews { view.isHidden = window.sendDialog ? view !== check : view === check }
        if window.sendDialog {
            let thumb = PrintTaskWindow.visible(in: window.pid)?.thumbnail
            let width = ceil(check.fittingSize.width) + 12
            let center = thumb?.midX ?? host.minX + min(110, host.width * 0.16)
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            let upperEdge = thumb.map { top - $0.minY } ?? host.maxY - 75
            let frame = NSRect(x: max(host.minX + 8, center - width / 2),
                               y: min(host.maxY - 42, upperEdge) - 32, width: width, height: 32)
            check.frame = NSRect(origin: .zero, size: frame.size)
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            return
        }
        layout()
        let defaultX = max(6, host.width - size.width - (host.width < 1450 ? 165 : 18))
        let x = host.minX + (anchor.map { $0.x * host.width } ?? defaultX)
        let y = host.maxY - (anchor.map { $0.y * host.height } ?? 128) - size.height
        let origin = clamped(NSPoint(x: x, y: y), to: host)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    @objc private func toggle() {
        collapsed.toggle()
        UserDefaults.standard.set(collapsed, forKey: "toolbarCollapsed")
        layout()
        sync(force: true)
    }

    @objc private func choose(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue, let tool = Tool(rawValue: id),
              let window = shown, StudioWindow.front()?.id == window.id else { return }
        run(tool, window)
    }
}
