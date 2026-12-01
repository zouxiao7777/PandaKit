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
        let autosave = AutoSave(support: support, studioProcesses: { [] })
        var intervals: [Double?] = []
        autosave.intervalChanged = { intervals.append($0) }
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
        func unit() -> NSPopUpButton { views().compactMap { $0 as? NSPopUpButton }.first! }
        func typeInterval(_ text: String) -> NSTextView {
            let amount = field()
            amount.selectText(nil)
            let editor = amount.currentEditor() as! NSTextView
            editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            return editor
        }
        let original = try Data(contentsOf: path)
        _ = typeInterval("0")
        button("确定").performClick(nil)
        precondition(window.isVisible && intervals == [3])
        precondition(views().contains { ($0 as? NSTextField)?.stringValue.contains("30 天") == true })
        let afterInvalid = try Data(contentsOf: path)
        precondition(original == afterInvalid)
        unit().selectItem(at: 1)
        let editor = typeInterval("1.5")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        precondition(!window.isVisible && intervals == [3, 90])
        for url in [path, fallback] {
            let saved = BSReadSettings(url.path)!
            precondition(saved["enabled"] as? Bool == true && saved["seconds"] as? Double == 5400)
        }
        _ = open(autosave)
        precondition(unit().indexOfSelectedItem == 1 && field().stringValue == "1.5")
        _ = typeInterval("2")
        button("启用工程定时保存").performClick(nil)
        button("取消").performClick(nil)
        precondition(!window.isVisible && intervals == [3, 90])
        _ = open(autosave)
        precondition(button("启用工程定时保存").state == .on && field().stringValue == "1.5")
        _ = typeInterval("5")
        window.performClose(nil)
        _ = open(autosave)
        precondition(field().stringValue == "1.5")
        button("启用工程定时保存").performClick(nil)
        button("确定").performClick(nil)
        precondition(!window.isVisible && intervals == [3, 90, nil])
        let restarted = AutoSave(support: support, studioProcesses: { [] })
        try FileManager.default.removeItem(at: path)
        let reopened = open(restarted, english: true)
        let buttons = controls(reopened.contentView!).compactMap { $0 as? NSButton }
        precondition(buttons.first { $0.title == "Enable timed project saving" }?.state == .off)
        precondition(buttons.contains { $0.title == "OK" } && buttons.contains { $0.title == "Cancel" })
        precondition(BSReadSettings(fallback.path)?["seconds"] as? Double == 5400)
        reopened.close()
        print("AutoSave settings: validated active text entry, confirmation, cancellation, close, scheduler updates and persisted settings")
    }
}
