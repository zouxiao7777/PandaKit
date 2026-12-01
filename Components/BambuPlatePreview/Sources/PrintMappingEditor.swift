import AppKit
import ScreenCaptureKit

enum AXPrint {
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let pos = attribute(element,kAXPositionAttribute), let size = attribute(element,kAXSizeAttribute),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue,.cgPoint,&p), AXValueGetValue(size as! AXValue,.cgSize,&s) else { return nil }
        return CGRect(origin:p,size:s)
    }
    static func windows(_ pid: pid_t) -> [AXUIElement] {
        attribute(AXUIElementCreateApplication(pid),kAXWindowsAttribute) as? [AXUIElement] ?? []
    }
    static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element,kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    static func taskName(_ pid: pid_t) -> String? {
        let tasks = windows(pid).filter { PrintTaskWindow.isTaskTitle(attribute($0,kAXTitleAttribute) as? String ?? "") }
        guard tasks.count == 1 else { return nil }
        return children(tasks[0]).first(where:{ attribute($0,kAXRoleAttribute) as? String == kAXStaticTextRole })
            .flatMap { attribute($0,kAXValueAttribute) as? String }
    }
}

struct PrintSlotOption {
    let tray: String, material: String, nozzle: String, color: String, reelImage: String
    let row: Int
    let enabled: Bool
    let button: AXUIElement
    var payload: [String:Any] { ["tray":tray,"material":material,"nozzle":nozzle,"color":color,"row":row,"enabled":enabled,"reelImage":reelImage] }
}

struct PrintAssignment: Equatable {
    let tray: String?, color: String?
    let unreadable: Bool
    private let observedSpoolColor: String?

    init(_ card: [String:Any]) {
        tray = card["tray"] as? String
        color = card["color"] as? String
        unreadable = card["unreadable"] as? Bool == true
        observedSpoolColor = card["observedSpoolColor"] as? String
    }
}

@MainActor
struct PrintMappingEditor {
    let pid: pid_t, windowID: CGWindowID, header: Header, slice: URL, modified: Date
    let taskName: String
    let isCurrent: () -> Bool
    static let changed = PreviewError("发送任务或槽位已经变化。请重新读取耗材 后再选择。","The print job or assignment changed. Read filaments again before choosing a slot.")
    static let unavailable = PreviewError("无法确认 Studio 的耗材列表。请保持当前发送窗口打开，再点耗材卡。","Could not identify the Studio filament picker. Keep the send dialog open and click the card again.")

    static func screenshot(_ window: SCWindow) async throws -> CGImage {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        return try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
    }
    func check() throws {
        guard AXIsProcessTrusted() else { throw PreviewError("更换槽位需要辅助功能权限。请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 PandaKit。","Allow PandaKit in System Settings → Privacy & Security → Accessibility to change slots.") }
        guard isCurrent(), mtime(slice) == modified, !taskName.isEmpty, AXPrint.taskName(pid) == taskName else { throw Self.changed }
    }
    func snapshot() async throws -> (SCWindow, [[String:Any]]) {
        try check()
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        guard let win = content.windows.first(where:{ $0.windowID == windowID && $0.owningApplication?.processID == pid }),
              PrintTaskWindow.isTaskTitle(win.title ?? "") || PrintTaskWindow.visible(in:pid)?.matches(win.frame) == true,
              header.grams != nil else { throw Self.changed }
        let image = try await Self.screenshot(win)
        let header = self.header
        let cards = try await Task.detached(priority:.userInitiated) {
            try MappingReader(image).read(colors:header.colors,slots:header.slots,grams:header.grams)
        }.value
        try check()
        return (win,cards)
    }
    private func list() -> [[String:Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]] ?? []
    }
    private func bounds(_ info: [String:Any]) -> CGRect? {
        (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation:$0) }
    }
    // Never pass a mouse event to a covered or moved dialog.
    private func clickCard(_ point: CGPoint, in frame: CGRect) throws {
        try check()
        var element: AXUIElement?
        var owner: pid_t = 0
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),Float(point.x),Float(point.y),&element) == .success,
              let element, AXUIElementGetPid(element,&owner) == .success, owner == pid,
              let hit = list().first(where:{ $0[kCGWindowOwnerPID as String] as? pid_t == pid && bounds($0)?.contains(point) == true }),
              hit[kCGWindowNumber as String] as? CGWindowID == windowID, bounds(hit) == frame else { throw Self.changed }
        for type in [CGEventType.leftMouseDown,.leftMouseUp] {
            guard let event = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left) else { throw Self.unavailable }
            event.post(tap:.cghidEventTap)
        }
    }
    func openPicker(slot: Int, expecting base: PrintAssignment? = nil) async throws -> (cards: [[String:Any]], options: [PrintSlotOption]) {
        try check()
        guard let app = NSRunningApplication(processIdentifier:pid), app.activate(options:[]) else { throw Self.unavailable }
        try await Task.sleep(nanoseconds:180_000_000)
        let (win,cards) = try await snapshot()
        guard let card = cards.first(where:{ $0["slot"] as? Int == slot }), (base == nil || base == PrintAssignment(card)), let x = card["clickX"] as? CGFloat, let y = card["clickY"] as? CGFloat else { throw Self.changed }
        let before = Set(list().compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        try clickCard(CGPoint(x:win.frame.minX+x*win.frame.width,y:win.frame.minY+y*win.frame.height),in:win.frame)
        for _ in 0..<10 {
            try await Task.sleep(nanoseconds:110_000_000)
            try check()
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw Self.changed }
            let popups = list().filter { info in
                guard let id = info[kCGWindowNumber as String] as? CGWindowID, !before.contains(id),
                      info[kCGWindowOwnerPID as String] as? pid_t == pid, let rect = bounds(info) else { return false }
                return rect.width > 120 && rect.height > 65
            }
            guard popups.count == 1, let rect = bounds(popups[0]), let id = popups[0][kCGWindowNumber as String] as? CGWindowID,
                  let ax = AXPrint.windows(pid).first(where:{ AXPrint.frame($0) == rect }) else { continue }
            let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard let popup = content.windows.first(where:{ $0.windowID == id && $0.owningApplication?.processID == pid }) else { continue }
            let image = try await Self.screenshot(popup)
            if let options = try? pickerOptions(ax,rect:rect,image:image), !options.isEmpty { return (cards,options) }
        }
        throw Self.unavailable
    }

    private func pickerOptions(_ root: AXUIElement, rect: CGRect, image: CGImage) throws -> [PrintSlotOption] {
        var options = [PrintSlotOption]()
        let sx = CGFloat(image.width)/rect.width, sy = CGFloat(image.height)/rect.height
        func visit(_ e: AXUIElement, depth: Int) throws {
            if AXPrint.attribute(e,kAXRoleAttribute) as? String == kAXButtonRole,
               let title = AXPrint.attribute(e,kAXTitleAttribute) as? String {
                let lines = title.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
                if lines.count >= 2, let tray = lines.first,
                   tray.range(of:#"^(?:[A-Z]{0,2}[- ]?\d{1,2}|HT-[A-Z])(?:[ -]Ext)?$"#,options:.regularExpression) != nil,
                   let frame = AXPrint.frame(e), rect.insetBy(dx:-1,dy:-1).contains(frame) {
                    let box = CGRect(x:(frame.minX-rect.minX)*sx,y:(frame.minY-rect.minY)*sy,width:frame.width*sx,height:frame.height*sy)
                    guard let cut = image.cropping(to:box.integral),
                          let appearance = try MappingReader(cut).pickerAppearance() else { throw Self.unavailable }
                    options.append(PrintSlotOption(tray: tray, material: lines[1],
                                                   nozzle: lines.dropFirst(2).joined(separator: " "),
                                                   color: appearance.color, reelImage: appearance.reelImage,
                                                   row: Int((frame.minY - rect.minY).rounded()),
                                                   enabled: appearance.selectable && AXPrint.attribute(e,kAXEnabledAttribute) as? Bool == true,
                                                   button: e))
                }
                return
            }
            if depth<10 { for child in AXPrint.children(e) { try visit(child,depth:depth+1) } }
        }
        try visit(root,depth:0)
        guard Set(options.map(\.tray)).count == options.count else { throw Self.unavailable }
        return options
    }
    func apply(slot: Int, base: PrintAssignment, choice: PrintSlotOption) async throws -> [[String:Any]] {
        func confirmed(_ cards: [[String:Any]]) -> Bool {
            guard let card = cards.first(where:{ $0["slot"] as? Int == slot }), card["tray"] as? String == choice.tray,
                  let hex = card["color"] as? String, let color = RGB(hex), let expected = RGB(choice.color) else { return false }
            return color.distance(expected) <= 14
        }
        let (_,before) = try await snapshot()
        if confirmed(before) { return before }
        let options = try await openPicker(slot:slot,expecting:base).options
        try check()
        guard let option = options.first(where:{ $0.tray == choice.tray && $0.material == choice.material && $0.nozzle == choice.nozzle && $0.color == choice.color && $0.enabled }),
              AXUIElementPerformAction(option.button,kAXPressAction as CFString) == .success else { throw Self.unavailable }
        for _ in 0..<3 {
            try await Task.sleep(nanoseconds:180_000_000)
            let (_,cards) = try await snapshot()
            if confirmed(cards) { return cards }
        }
        throw PreviewError("Studio 未确认此次槽位更改。请检查发送窗口后重新读取。","Studio did not confirm the new assignment. Check the send dialog and read again.")
    }
}
