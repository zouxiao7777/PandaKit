import AppKit

enum SaveResult {
    case paused, busy, unsaved, clean, dispatched, confirmed, unconfirmed, unavailable, permission, legacy, changed
    func title(_ english: Bool) -> String {
        switch self {
        case .paused: return english ? "AutoSave is paused." : "自动保存已暂停。"
        case .busy: return english ? "Studio is busy. Saving will be retried." : "正在编辑或有对话框，稍后再试。"
        case .unsaved: return english ? "Save this project manually once first." : "新项目请先手动保存一次。"
        case .clean: return english ? "All changes are saved." : "项目没有待保存的修改。"
        case .dispatched: return english ? "Saving…" : "正在保存…"
        case .confirmed: return english ? "Saved" : "已保存"
        case .unconfirmed: return english ? "Check the save result in Studio." : "请回 Studio 确认保存结果。"
        case .unavailable: return english ? "Open an editable Studio project." : "请打开可编辑的 Studio 项目。"
        case .permission: return english ? "Allow PandaKit in Accessibility to control Studio." : "请在系统的「辅助功能」设置中允许 PandaKit 操作 Studio。"
        case .legacy: return english ? "The existing AutoSave extension handles this window’s timer." : "当前窗口由已有的自动保存扩展计时。"
        case .changed: return english ? "The selected project window changed. Refresh and select it again." : "所选项目窗口已变化，请刷新并重新选择。"
        }
    }
}

private func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success ? value : nil
}
private func node(_ element: AXUIElement, _ key: String) -> AXUIElement? {
    guard let result = attribute(element, key), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
    return (result as! AXUIElement)
}
private func nodes(_ element: AXUIElement, _ key: String) -> [AXUIElement] {
    attribute(element, key) as? [AXUIElement] ?? []
}
private func title(_ element: AXUIElement) -> String { attribute(element, kAXTitleAttribute) as? String ?? "" }

// Keep the window that received Save so a project/window switch cannot confirm another save.
struct StudioSaveReceipt {
    let window: AXUIElement
    let name: String
    var target: StudioSaveTarget?
    func confirmed() -> Bool {
        !name.isEmpty && (target?.sessionMatches() ?? true) && title(window).trimmingCharacters(in: .whitespaces) == name
    }
}

struct StudioSaveTarget: Hashable {
    let pid: pid_t
    let session: URL
    let origin: URL?
    let window: AXUIElement?

    var identity: String { session.lastPathComponent + "|" + (origin?.standardizedFileURL.path ?? "") }
    var settingsKey: String? {
        guard let origin, origin.pathExtension.lowercased() == "3mf" else { return nil }
        return origin.resolvingSymlinksInPath().standardizedFileURL.path
    }

    func sessionMatches() -> Bool {
        guard Int32(contents(session.appendingPathComponent("lock.txt")) ?? "") == pid else { return false }
        let path = contents(session.appendingPathComponent("origin.txt")) ?? ""
        return path.isEmpty ? origin == nil : URL(fileURLWithPath: path).standardizedFileURL == origin?.standardizedFileURL
    }
}

enum StudioSave {
    private static func hasModalWindow(_ app: AXUIElement) -> Bool {
        nodes(app, kAXWindowsAttribute).contains { window in
            (attribute(window, kAXModalAttribute) as? Bool == true) || !nodes(window, "AXSheets").isEmpty
                || nodes(window, kAXChildrenAttribute).contains { (attribute($0, kAXRoleAttribute) as? String) == kAXSheetRole }
        }
    }

    static func projects(preferred: pid_t?) -> [StudioSaveTarget] {
        let projects = StudioProject.running(lastActive: preferred, all: true, metadataOnly: true)
        let trusted = AXIsProcessTrusted()
        return projects.map { project in
            var matching: [AXUIElement] = []
            if trusted {
                let app = AXUIElementCreateApplication(project.pid)
                AXUIElementSetMessagingTimeout(app, 0.3)
                let siblings = projects.filter { $0.pid == project.pid }
                matching = nodes(app, kAXWindowsAttribute).filter { window in
                    guard attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return false }
                    if let document = attribute(window, kAXDocumentAttribute) as? String, !document.isEmpty {
                        let url = document.hasPrefix("/") ? URL(fileURLWithPath: document) : URL(string: document)
                        return url?.isFileURL == true && url?.standardizedFileURL == project.origin?.standardizedFileURL
                    }
                    guard project.origin != nil else { return siblings.count == 1 }
                    let name = title(window).trimmingCharacters(in: CharacterSet(charactersIn: "* "))
                    let candidates = siblings.filter {
                        $0.origin?.lastPathComponent == name || $0.origin?.deletingPathExtension().lastPathComponent == name
                    }
                    return candidates.count == 1 && candidates[0].session == project.session
                }
            }
            return StudioSaveTarget(pid: project.pid, session: project.session, origin: project.origin,
                                    window: matching.count == 1 ? matching[0] : nil)
        }
    }

    static func timerProjects() -> [StudioSaveTarget] {
        StudioProject.running(lastActive: nil, all: true, metadataOnly: true).map {
            StudioSaveTarget(pid: $0.pid, session: $0.session, origin: $0.origin, window: nil)
        }
    }

    static func focus(_ target: StudioSaveTarget) -> SaveResult? {
        guard AXIsProcessTrusted() else { return .permission }
        guard let window = target.window, target.sessionMatches(),
              projects(preferred: target.pid).contains(target),
              let app = NSRunningApplication(processIdentifier: target.pid), isStudio(app) else { return .changed }
        let element = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        guard !hasModalWindow(element) else { return .busy }
        if attribute(window, kAXMinimizedAttribute) as? Bool == true {
            guard AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success else { return .unavailable }
        }
        app.unhide()
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        guard app.activate(), AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success else { return .unavailable }
        return nil
    }

    private static func fileMenu(_ app: AXUIElement) -> [AXUIElement]? {
        guard let bar = node(app, kAXMenuBarAttribute),
              let file = nodes(bar, kAXChildrenAttribute).first(where: { ["文件", "檔案", "File"].contains(title($0)) }),
              let menu = nodes(file, kAXChildrenAttribute).first else { return nil }
        return nodes(menu, kAXChildrenAttribute)
    }

    private static func legacyMenu(_ items: [AXUIElement]) -> Bool {
        items.contains { item in
            let label = title(item)
            // The existing timer shows its interval or paused state in the File menu.
            // PandaKit's settings submenu also has the plain title “AutoSave”.
            if label.hasPrefix("自动保存（") || label.hasPrefix("AutoSave (") { return true }
            guard label.hasPrefix("自动保存") || label.hasPrefix("AutoSave") else { return false }
            return nodes(item, kAXChildrenAttribute).flatMap { nodes($0, kAXChildrenAttribute) }.contains {
                ["启用自动保存", "Enable AutoSave"].contains(title($0))
            }
        }
    }

    static func hasLegacyTimer(pid: pid_t) -> Bool {
        guard AXIsProcessTrusted(), isStudio(NSRunningApplication(processIdentifier: pid)) else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return fileMenu(app).map(legacyMenu) ?? false
    }

    static func perform(pid: pid_t, target requested: StudioSaveTarget?, manual: Bool) -> (SaveResult, StudioSaveReceipt?) {
        guard AXIsProcessTrusted() else { return (.permission, nil) }
        guard isStudio(NSRunningApplication(processIdentifier: pid)) else { return (.unavailable, nil) }
        var target = requested
        if let expected = requested {
            guard expected.pid == pid, expected.sessionMatches() else { return (.changed, nil) }
            let matches = projects(preferred: pid).filter {
                $0.pid == pid && $0.session == expected.session && $0.origin == expected.origin && $0.window != nil &&
                    (!manual || $0.window == expected.window)
            }
            guard matches.count == 1 else { return (.changed, nil) }
            target = matches[0]
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let items = fileMenu(app) else { return (.unavailable, nil) }
        if !manual && legacyMenu(items) { return (.legacy, nil) }
        guard let window = node(app, kAXFocusedWindowAttribute) ?? node(app, kAXMainWindowAttribute) else { return (.busy, nil) }
        let modal = hasModalWindow(app)
        let editing = node(app, kAXFocusedUIElementAttribute).map {
            ["AXTextArea","AXTextField","AXComboBox","AXSearchField"].contains(attribute($0, kAXRoleAttribute) as? String ?? "")
        } ?? false
        if let target, target.window != window { return (modal ? .busy : .changed, nil) }
        if let target, target.origin == nil { return (.unsaved, nil) }
        guard let save = items.first(where: {
            (attribute($0,kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "s"
                && (attribute($0,kAXMenuItemCmdModifiersAttribute) as? Int) == 0
        }), let reveal = items.first(where: {
            ["在文件夹中显示项目","在資料夾中顯示專案","Show Project in Folder"].contains(title($0))
        }) else { return (.unavailable, nil) }
        let currentTitle = title(window)
        let state = BSSaveDecision(true, modal, editing, attribute(reveal, kAXEnabledAttribute) as? Bool == true,
                                   attribute(save, kAXEnabledAttribute) as? Bool == true, currentTitle.hasPrefix("*"))
        switch state {
        case .busy: return (.busy, nil)
        case .needsPath: return (.unsaved, nil)
        case .clean: return (.clean, nil)
        case .ready:
            if let target {
                guard target.sessionMatches(), target.window == (node(app, kAXFocusedWindowAttribute) ?? node(app, kAXMainWindowAttribute)),
                      title(window) == currentTitle else { return (.changed, nil) }
            }
            guard AXUIElementPerformAction(save, kAXPressAction as CFString) == .success else { return (.unconfirmed, nil) }
            return (.dispatched, StudioSaveReceipt(window: window, name: String(currentTitle.dropFirst()).trimmingCharacters(in: .whitespaces), target: target))
        default: return (.unavailable, nil)
        }
    }
}
