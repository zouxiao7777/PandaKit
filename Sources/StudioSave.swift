import AppKit

enum SaveResult {
    case paused, busy, unsaved, clean, dispatched, confirmed, unconfirmed, unavailable, permission, legacy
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
        case .permission: return english ? "Allow PandaKit in Accessibility to save projects." : "请在系统的「辅助功能」设置中允许 PandaKit 保存项目。"
        case .legacy: return english ? "The existing AutoSave extension handles this window’s timer." : "当前窗口由已有的自动保存扩展计时。"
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
    func confirmed() -> Bool {
        !name.isEmpty && title(window).trimmingCharacters(in: .whitespaces) == name
    }
}

enum StudioSave {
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
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return fileMenu(app).map(legacyMenu) ?? false
    }

    static func perform(pid: pid_t, manual: Bool) -> (SaveResult, StudioSaveReceipt?) {
        guard AXIsProcessTrusted() else { return (.permission, nil) }
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.bambulab.bambu-studio" else { return (.unavailable, nil) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let items = fileMenu(app) else { return (.unavailable, nil) }
        if !manual && legacyMenu(items) { return (.legacy, nil) }
        guard let window = node(app, kAXFocusedWindowAttribute) ?? node(app, kAXMainWindowAttribute) else { return (.busy, nil) }
        let modal = nodes(app, kAXWindowsAttribute).contains { w in
            (attribute(w, kAXModalAttribute) as? Bool == true) || !nodes(w, "AXSheets").isEmpty
                || nodes(w, kAXChildrenAttribute).contains { (attribute($0, kAXRoleAttribute) as? String) == kAXSheetRole }
        }
        let editing = node(app, kAXFocusedUIElementAttribute).map {
            ["AXTextArea","AXTextField","AXComboBox","AXSearchField"].contains(attribute($0, kAXRoleAttribute) as? String ?? "")
        } ?? false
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
            guard AXUIElementPerformAction(save, kAXPressAction as CFString) == .success else { return (.unconfirmed, nil) }
            return (.dispatched, StudioSaveReceipt(window: window, name: String(currentTitle.dropFirst()).trimmingCharacters(in: .whitespaces)))
        default: return (.unavailable, nil)
        }
    }
}
