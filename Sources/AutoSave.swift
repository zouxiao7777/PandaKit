import AppKit

final class AutoSave: NSObject {
    private let fileManager = FileManager.default
    private let support: URL
    private let studioProcesses: () -> Set<pid_t>
    private var legacyHostSelected = false

    init(support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
         studioProcesses: @escaping () -> Set<pid_t> = {
             Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.bambulab.bambu-studio").map(\.processIdentifier))
         }) {
        self.support = support
        self.studioProcesses = studioProcesses
        super.init()
    }
    private var settingsPath: URL {
        let old = support.appendingPathComponent("BambuStudio/plugins/autosave-settings.json")
        if legacyHostSelected || fileManager.fileExists(atPath: old.path) { return old }
        return support.appendingPathComponent("PandaKit/autosave-settings.json")
    }
    private var settings: [AnyHashable: Any] { BSReadSettings(settingsPath.path) ?? [:] }
    private var deadline: [pid_t: TimeInterval] = [:]
    private var status: [pid_t: String] = [:]
    private var pending = Set<pid_t>()
    private var previous: [AnyHashable: Any] = [:]
    private let queue = DispatchQueue(label: "local.pandakit.autosave")
    private var timer: Timer?
    private var window: PandaKitWindow?
    private var studio: pid_t?
    private var english = false
    private var enabled = NSButton()
    private var amount = NSTextField()
    private var unit = NSPopUpButton()
    private var message = NSTextField(labelWithString: "")

    var intervalChanged: ((Double?) -> Void)?

    private func reportInterval(_ settings: [AnyHashable: Any]) {
        let seconds = settings["seconds"] as? Double ?? 180
        intervalChanged?(settings["enabled"] as? Bool == true ? seconds / 60 : nil)
    }

    func start() {
        previous = settings
        reportInterval(previous)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        let values = settings
        let interval = values["seconds"] as? Double ?? 180
        if BSScheduleChanged(previous, values) {
            deadline.removeAll()
            reportInterval(values)
        }
        previous = values
        guard values["enabled"] as? Bool == true, AXIsProcessTrusted() else { return }
        let ids = studioProcesses()
        deadline = deadline.filter { ids.contains($0.key) }
        status = status.filter { ids.contains($0.key) }
        let now = ProcessInfo.processInfo.systemUptime
        for id in ids {
            let due = deadline[id] ?? (now + interval)
            if now >= due {
                deadline[id] = now + interval
                save(id, manual: false)
            } else { deadline[id] = due }
        }
    }

    private func setStatus(_ text: String, for pid: pid_t) {
        status[pid] = text
        if studio == pid { message.stringValue = text }
    }

    private func save(_ pid: pid_t, manual: Bool) {
        guard pending.insert(pid).inserted else { return }
        queue.async {
            let (outcome, receipt) = StudioSave.perform(pid: pid, manual: manual)
            DispatchQueue.main.async {
                self.setStatus(outcome.title(self.english), for: pid)
                if outcome == .busy && !manual { self.deadline[pid] = ProcessInfo.processInfo.systemUptime + 10 }
                guard let receipt else { self.pending.remove(pid); return }
                self.queue.asyncAfter(deadline: .now() + 1.0) {
                    let confirmed = receipt.confirmed()
                    DispatchQueue.main.async {
                        self.pending.remove(pid)
                        let text = confirmed ? SaveResult.confirmed.title(self.english) + " · " + Date().formatted(date: .omitted,time: .standard)
                                             : SaveResult.unconfirmed.title(self.english)
                        self.setStatus(text, for: pid)
                    }
                }
            }
        }
    }

    func show(studio pid: pid_t?, english: Bool) {
        self.studio = pid
        legacyHostSelected = pid.map { StudioSave.hasLegacyTimer(pid: $0) } ?? false
        self.english = english
        let s = settings
        let w = window ?? PandaKitWindow(size: NSSize(width: 460, height: 266), minimum: NSSize(width: 460, height: 266))
        if window == nil { w.center() }
        window = w
        w.title = english ? "PandaKit · AutoSave" : "PandaKit · 自动保存"
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 13
        stack.edgeInsets = NSEdgeInsets(top:20,left:22,bottom:20,right:22)
        enabled = NSButton(checkboxWithTitle: english ? "Enable timed project saving" : "启用工程定时保存", target:nil, action:nil)
        enabled.state = s["enabled"] as? Bool == true ? .on : .off
        stack.addArrangedSubview(enabled)
        amount = NSTextField(string: (s["amount"] as? NSNumber)?.stringValue ?? "3")
        amount.target = self
        amount.action = #selector(confirmSettings)
        amount.cell?.sendsActionOnEndEditing = false
        amount.widthAnchor.constraint(equalToConstant:64).isActive = true
        unit = NSPopUpButton(); unit.addItems(withTitles:english ? ["Minutes","Hours"] : ["分钟","小时"])
        unit.selectItem(at:s["unit"] as? String == "hours" ? 1:0)
        stack.addArrangedSubview(NSStackView(views:[NSTextField(labelWithString: english ? "Every" : "每"),amount,unit]))
        let hint = NSTextField(wrappingLabelWithString:english ? "Save a new project once first. AutoSave waits during dialogs or text entry." : "新工程请先手动保存一次。有对话框或正在输入文字时会推迟保存。")
        hint.preferredMaxLayoutWidth = 408; stack.addArrangedSubview(hint)
        message = NSTextField(wrappingLabelWithString:AXIsProcessTrusted() ? (pid.flatMap{status[$0]} ?? (english ? "Ready" : "就绪")) : SaveResult.permission.title(english))
        message.preferredMaxLayoutWidth = 408; stack.addArrangedSubview(message)
        let now = NSButton(title:english ? "Save project now" : "立即保存工程", target:self, action:#selector(saveNow))
        now.isEnabled = pid != nil
        let buttons = NSStackView(views:[now])
        if !AXIsProcessTrusted() {
            buttons.addArrangedSubview(NSButton(title:english ? "Allow access…" : "授权辅助功能…",target:self,action:#selector(requestAccess)))
        }
        stack.addArrangedSubview(buttons)
        w.showForm(stack)
        let cancel = NSButton(title: english ? "Cancel" : "取消", target: w, action: #selector(NSWindow.performClose(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let confirm = NSButton(title: english ? "OK" : "确定", target: self, action: #selector(confirmSettings))
        confirm.bezelStyle = .rounded
        confirm.bezelColor = .controlAccentColor
        confirm.keyEquivalent = "\r"
        w.defaultButtonCell = confirm.cell as? NSButtonCell
        let footer = NSStackView(views: [cancel, confirm])
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false
        if let content = w.contentView {
            content.addSubview(footer)
            NSLayoutConstraint.activate([
                cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 72),
                confirm.widthAnchor.constraint(equalTo: cancel.widthAnchor),
                footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
                footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16)
            ])
        }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc private func requestAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
    @objc private func saveNow() {
        guard let studio else {return}
        if !AXIsProcessTrusted() { requestAccess(); return }
        save(studio, manual:true)
    }
    @objc private func confirmSettings() {
        let unitName = unit.indexOfSelectedItem == 1 ? "hours" : "minutes"
        var seconds: Double = 0
        let input = amount.currentEditor()?.string ?? amount.stringValue
        guard BSIntervalSeconds(input, unitName, &seconds) else {
            message.stringValue = english ? "Choose an interval from 1 minute to 30 days." : "请输入 1 分钟至 30 天内的间隔。"
            amount.selectText(nil)
            return
        }
        var s = settings
        let turningOn = enabled.state == .on && s["enabled"] as? Bool != true
        s["unit"] = unitName; s["amount"] = seconds / (unitName == "hours" ? 3600 : 60)
        s["seconds"] = seconds; s["enabled"] = enabled.state == .on
        do {
            let path = settingsPath
            try fileManager.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
            var error: NSError?
            guard BSWriteSettings(path.path, s, &error) else { throw error ?? CocoaError(.fileWriteUnknown) }
            let own = support.appendingPathComponent("PandaKit/autosave-settings.json")
            if own != path {
                // The legacy settings file above is authoritative while it exists.
                // Keep a fallback for users who later remove the legacy extension.
                do {
                    try fileManager.createDirectory(at: own.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard BSWriteSettings(own.path, s, &error) else { throw error ?? CocoaError(.fileWriteUnknown) }
                } catch { NSLog("AutoSave could not mirror its legacy settings: %@", error.localizedDescription) }
            }
            if BSScheduleChanged(previous,s) { deadline.removeAll() }
            previous = s
            reportInterval(s)
            window?.close()
            if turningOn && !AXIsProcessTrusted() { requestAccess() }
        } catch { message.stringValue = error.localizedDescription }
    }
}
