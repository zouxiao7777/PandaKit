import AppKit

@main struct AutoSaveSettingsTests {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: support) }
        let path = support.appendingPathComponent("BambuStudio/plugins/autosave-settings.json")
        let fallback = support.appendingPathComponent("PandaKit/autosave-settings.json")
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let initial: [String: Any] = ["enabled": true, "amount": 3, "unit": "minutes", "seconds": 180]
        try JSONSerialization.data(withJSONObject: initial).write(to: path)
        func target(_ pid: pid_t, _ session: String, _ path: String, windowID: pid_t) -> StudioSaveTarget {
            StudioSaveTarget(pid: pid, session: support.appendingPathComponent(session), origin: URL(fileURLWithPath: path),
                             window: AXUIElementCreateApplication(windowID))
        }
        let a = target(101, "A", "/a/Model.3mf", windowID: 1101)
        let b = target(102, "B", "/b/Model.3mf", windowID: 1102)
        try FileManager.default.createDirectory(at: b.session, withIntermediateDirectories: true)
        let lock = b.session.appendingPathComponent("lock.txt"), origin = b.session.appendingPathComponent("origin.txt")
        try String(b.pid).write(to: lock, atomically: true, encoding: .utf8)
        try b.origin!.path.write(to: origin, atomically: true, encoding: .utf8)
        precondition(b.sessionMatches())
        try a.origin!.path.write(to: origin, atomically: true, encoding: .utf8)
        precondition(!b.sessionMatches())
        try b.origin!.path.write(to: origin, atomically: true, encoding: .utf8)
        try String(a.pid).write(to: lock, atomically: true, encoding: .utf8)
        precondition(!b.sessionMatches())
        var running: [StudioSaveTarget] = [a, b]
        var focused: [StudioSaveTarget] = []
        let saved = DispatchSemaphore(value: 0)
        var savedTarget: StudioSaveTarget?
        var currentTime: TimeInterval = 0
        var legacy = Set<pid_t>()
        var manualSave = false
        let autosave = AutoSave(support: support, studioProcesses: { Set(running.map(\.pid)) }, runningProjects: { _ in running }, timerProjects: { running },
                                performSave: { pid, project, manual in
                                    precondition(project?.pid == pid)
                                    savedTarget = project
                                    manualSave = manual
                                    saved.signal()
                                    return (.clean, nil)
                                }, focusProject: { focused.append($0); return nil }, hasAccess: { true },
                                hasLegacyTimer: { legacy.contains($0) }, uptime: { currentTime })
        autosave.start()

        func open(_ autosave: AutoSave, english: Bool = false) -> NSWindow {
            autosave.show(studio: nil, english: english)
            return app.windows.first { $0.isVisible && $0.title.hasPrefix("PandaKit · ") }!
        }
        func controls(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(controls) }
        let window = open(autosave)
        func views() -> [NSView] { controls(window.contentView!) }
        func button(_ title: String) -> NSButton {
            views().compactMap { $0 as? NSButton }.first { $0.title == title }!
        }
        func field() -> NSTextField { views().compactMap { $0 as? NSTextField }.first { $0.isEditable }! }
        func unit() -> NSPopUpButton { views().compactMap { $0 as? NSPopUpButton }.first { $0.itemTitles.contains("分钟") }! }
        func picker() -> NSPopUpButton { views().compactMap { $0 as? NSPopUpButton }.first { $0.identifier?.rawValue == "runningProjects" }! }
        func typeInterval(_ text: String) -> NSTextView {
            let amount = field()
            amount.selectText(nil)
            let editor = amount.currentEditor() as! NSTextView
            editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            return editor
        }
        let original = try Data(contentsOf: path)
        func choose(_ target: StudioSaveTarget) {
            picker().select(picker().itemArray.first { $0.toolTip == target.origin?.path }!)
            _ = picker().sendAction(picker().action, to: picker().target)
        }
        precondition(picker().numberOfItems == 2 && picker().selectedItem?.toolTip == a.origin?.path)
        _ = typeInterval("17")
        unit().selectItem(at: 1)
        button("启用项目定时保存").performClick(nil)
        choose(b)
        running.reverse()
        button("刷新").performClick(nil)
        func amount() -> String { field().currentEditor()?.string ?? field().stringValue }
        precondition(picker().selectedItem?.toolTip == b.origin?.path && amount() == "3")
        precondition(unit().indexOfSelectedItem == 0 && button("启用项目定时保存").state == .on)
        _ = typeInterval("1")
        choose(a)
        precondition(amount() == "17" && unit().indexOfSelectedItem == 1 && button("启用项目定时保存").state == .off)
        choose(b)
        button("刷新").performClick(nil)
        precondition(amount() == "1" && unit().indexOfSelectedItem == 0)
        currentTime = 30
        button("确定").performClick(nil)
        precondition(!window.isVisible && autosave.intervalMinutes(for: b.pid) == 1 && autosave.intervalMinutes(for: a.pid) == 3)
        let afterProjectSave = try Data(contentsOf: path)
        precondition(original == afterProjectSave)
        func advance(_ time: TimeInterval, expect target: StudioSaveTarget?) {
            currentTime = time
            autosave.tick()
            if let target {
                precondition(saved.wait(timeout: .now() + 2) == .success && savedTarget == target && !manualSave)
            } else { precondition(saved.wait(timeout: .now() + 0.05) == .timedOut) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        advance(89, expect: nil)
        advance(90, expect: b)
        _ = open(autosave)
        choose(b)
        button("启用项目定时保存").performClick(nil)
        button("确定").performClick(nil)
        precondition(autosave.intervalMinutes(for: b.pid) == nil)
        advance(150, expect: nil)
        advance(180, expect: a) // Changing B did not restart A's original three-minute timer.
        let reread = AutoSave(support: support, studioProcesses: { [a.pid,b.pid] }, runningProjects: { _ in running },
                              timerProjects: { running }, hasAccess: { false }, hasLegacyTimer: { _ in false })
        reread.tick()
        precondition(reread.intervalMinutes(for: a.pid) == 3 && reread.intervalMinutes(for: b.pid) == nil)
        _ = open(autosave)
        choose(b)
        legacy.insert(b.pid)
        button("刷新").performClick(nil)
        precondition(!button("确定").isEnabled && !button("启用项目定时保存").isEnabled &&
                     autosave.intervalMinutes(for: b.pid) == 3)
        legacy.remove(b.pid)
        button("刷新").performClick(nil)
        precondition(button("确定").isEnabled && button("启用项目定时保存").state == .off && amount() == "1")
        savedTarget = nil
        button("打开当前项目").performClick(nil)
        precondition(focused == [b] && savedTarget == nil)
        button("立即保存项目").performClick(nil)
        precondition(saved.wait(timeout: .now() + 2) == .success && savedTarget == b && manualSave)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        func verifyStale(_ replacement: StudioSaveTarget) {
            running = [a,b]
            button("刷新").performClick(nil)
            choose(b)
            running = [a,replacement]
            _ = typeInterval("2")
            button("确定").performClick(nil)
            precondition(window.isVisible && !button("确定").isEnabled)
            running = [a,b]
            button("刷新").performClick(nil)
            choose(b)
            running = [a,replacement]
            button("打开当前项目").performClick(nil)
            precondition(focused == [b] && !button("立即保存项目").isEnabled && !button("打开当前项目").isEnabled)
            running = [a,b]
            button("刷新").performClick(nil)
            choose(b)
            running = [a,replacement]
            button("立即保存项目").performClick(nil)
            precondition(!button("立即保存项目").isEnabled && saved.wait(timeout: .now()) == .timedOut)
        }
        verifyStale(target(b.pid, "new-session", "/b/Model.3mf", windowID: 1102))
        verifyStale(target(b.pid, "B", "/other/Model.3mf", windowID: 1102))
        verifyStale(target(b.pid, "B", "/b/Model.3mf", windowID: 1103))
        running = []
        button("刷新").performClick(nil)
        precondition(!picker().isEnabled && !button("打开当前项目").isEnabled)
        precondition(button("启用默认定时保存").state == .on && amount() == "3")
        _ = typeInterval("0")
        button("确定").performClick(nil)
        precondition(window.isVisible)
        precondition(views().contains { ($0 as? NSTextField)?.stringValue.contains("30 天") == true })
        let afterInvalid = try Data(contentsOf: path)
        precondition(original == afterInvalid)
        unit().selectItem(at: 1)
        let editor = typeInterval("1.5")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        precondition(!window.isVisible)
        for url in [path, fallback] {
            let saved = BSReadSettings(url.path)!
            precondition(saved["enabled"] as? Bool == true && saved["seconds"] as? Double == 5400)
        }
        _ = open(autosave)
        precondition(unit().indexOfSelectedItem == 1 && field().stringValue == "1.5")
        _ = typeInterval("2")
        button("启用默认定时保存").performClick(nil)
        button("取消").performClick(nil)
        precondition(!window.isVisible)
        _ = open(autosave)
        precondition(button("启用默认定时保存").state == .on && field().stringValue == "1.5")
        _ = typeInterval("5")
        window.performClose(nil)
        _ = open(autosave)
        precondition(field().stringValue == "1.5")
        button("启用默认定时保存").performClick(nil)
        button("确定").performClick(nil)
        precondition(!window.isVisible)
        let restarted = AutoSave(support: support, studioProcesses: { [] }, runningProjects: { _ in [] })
        try FileManager.default.removeItem(at: path)
        let reopened = open(restarted, english: true)
        let buttons = controls(reopened.contentView!).compactMap { $0 as? NSButton }
        precondition(buttons.first { $0.title == "Enable default timed saving" }?.state == .off)
        precondition(buttons.contains { $0.title == "OK" } && buttons.contains { $0.title == "Cancel" })
        precondition(BSReadSettings(fallback.path)?["seconds"] as? Double == 5400)
        reopened.close()
        running = [a,b]
        _ = open(autosave)
        choose(b)
        precondition(button("启用项目定时保存").state == .off && amount() == "1")
        button("启用项目定时保存").performClick(nil)
        button("确定").performClick(nil)
        precondition(autosave.intervalMinutes(for: a.pid) == nil && autosave.intervalMinutes(for: b.pid) == 1)
        advance(currentTime + 60, expect: b)
        print("PASS AutoSave per-project dispatch, inherited defaults, independent deadlines, persisted overrides, drafts, scoped actions and stale windows")
    }
}
