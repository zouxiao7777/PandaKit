import AppKit

private struct AutoSaveSchedule: Codable, Equatable {
    var enabled: Bool
    var amount: Double
    var unit: String

    init(enabled: Bool, amount: Double, unit: String) {
        self.enabled = enabled; self.amount = amount; self.unit = unit
    }
    init(_ settings: [AnyHashable: Any]) {
        self.init(enabled: settings["enabled"] as? Bool == true,
                  amount: settings["amount"] as? Double ?? 3, unit: settings["unit"] as? String ?? "minutes")
    }
    var seconds: Double { amount * (unit == "hours" ? 3600 : 60) }
    var minutes: Double? { enabled ? seconds / 60 : nil }
    var amountText: String { amount.rounded() == amount ? String(format: "%.0f", amount) : String(amount) }
}

final class AutoSave: NSObject {
    private let fileManager = FileManager.default
    private let support: URL
    private let studioProcesses: () -> Set<pid_t>
    private let runningProjects: (pid_t?) -> [StudioSaveTarget]
    private let timerProjects: () -> [StudioSaveTarget]
    private let performSave: (pid_t, StudioSaveTarget?, Bool) -> (SaveResult, StudioSaveReceipt?)
    private let focusProject: (StudioSaveTarget) -> SaveResult?
    private let hasAccess: () -> Bool
    private let hasLegacyTimer: (pid_t) -> Bool
    private let uptime: () -> TimeInterval
    private var legacyHostSelected = false

    init(support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
         studioProcesses: @escaping () -> Set<pid_t> = {
             Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.bambulab.bambu-studio").map(\.processIdentifier))
         }, runningProjects: @escaping (pid_t?) -> [StudioSaveTarget] = StudioSave.projects,
         timerProjects: @escaping () -> [StudioSaveTarget] = StudioSave.timerProjects,
         performSave: @escaping (pid_t, StudioSaveTarget?, Bool) -> (SaveResult, StudioSaveReceipt?) = StudioSave.perform,
         focusProject: @escaping (StudioSaveTarget) -> SaveResult? = StudioSave.focus,
         hasAccess: @escaping () -> Bool = AXIsProcessTrusted,
         hasLegacyTimer: @escaping (pid_t) -> Bool = StudioSave.hasLegacyTimer,
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.support = support
        self.studioProcesses = studioProcesses
        self.runningProjects = runningProjects
        self.timerProjects = timerProjects
        self.performSave = performSave
        self.focusProject = focusProject
        self.hasAccess = hasAccess
        self.hasLegacyTimer = hasLegacyTimer
        self.uptime = uptime
        super.init()
        defaultSchedule = AutoSaveSchedule(settings)
        do { overrides = try storedOverrides() } catch { NSLog("AutoSave could not read project schedules: %@", error.localizedDescription) }
        projectPicker.widthAnchor.constraint(equalToConstant: 260).isActive = true
        projectPicker.menu?.autoenablesItems = false
    }
    private var settingsPath: URL {
        let old = support.appendingPathComponent("BambuStudio/plugins/autosave-settings.json")
        if legacyHostSelected || fileManager.fileExists(atPath: old.path) { return old }
        return support.appendingPathComponent("PandaKit/autosave-settings.json")
    }
    private var settings: [AnyHashable: Any] { BSReadSettings(settingsPath.path) ?? [:] }
    private var projectSettingsPath: URL { support.appendingPathComponent("PandaKit/autosave-projects.json") }
    private var overrides: [String: AutoSaveSchedule] = [:]
    private var defaultSchedule = AutoSaveSchedule([:])
    private var activeTimers: [pid_t: (target: StudioSaveTarget?, minutes: Double?, due: TimeInterval)] = [:]
    private var legacyTimers: [pid_t: Bool] = [:]
    private var status: [pid_t: (target: StudioSaveTarget?, text: String)] = [:]
    private var pending = Set<pid_t>()
    private let queue = DispatchQueue(label: "local.pandakit.autosave")
    private var timer: Timer?
    private var window: PandaKitWindow?
    private var projects: [StudioSaveTarget] = []
    private var selected: StudioSaveTarget?
    private let projectPicker = NSPopUpButton()
    private let nowButton = NSButton()
    private let openButton = NSButton()
    private var english = false
    private var enabled = NSButton()
    private var amount = NSTextField()
    private var unit = NSPopUpButton()
    private var confirm = NSButton()
    private var message = NSTextField(labelWithString: "")
    private var hint = NSTextField(wrappingLabelWithString: "")
    private enum Scope: Hashable { case defaults, project(StudioSaveTarget), unavailable }
    private var scope: Scope = .unavailable
    private struct Draft { let enabled: Bool; let amount: String; let unit: Int }
    private var drafts: [Scope: Draft] = [:]

    private func storedOverrides() throws -> [String: AutoSaveSchedule] {
        guard fileManager.fileExists(atPath: projectSettingsPath.path) else { return [:] }
        let stored = try JSONDecoder().decode([String: AutoSaveSchedule].self, from: Data(contentsOf: projectSettingsPath))
        guard stored.values.allSatisfy({ ["minutes","hours"].contains($0.unit) && (60...2592000).contains($0.seconds) }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return stored
    }
    private func schedule(for target: StudioSaveTarget?) -> AutoSaveSchedule {
        target?.settingsKey.flatMap { overrides[$0] } ?? defaultSchedule
    }
    func intervalMinutes(for pid: pid_t) -> Double? {
        if legacyTimers[pid] == nil { legacyTimers[pid] = hasLegacyTimer(pid) }
        if legacyTimers[pid] == true { return defaultSchedule.minutes }
        if let active = activeTimers[pid] { return active.minutes }
        return defaultSchedule.minutes
    }

    func start() {
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    func tick() {
        let now = uptime()
        defaultSchedule = AutoSaveSchedule(settings)
        let ids = studioProcesses()
        let projects = Dictionary(grouping: ids.isEmpty ? [] : timerProjects(), by: \.pid)
        activeTimers = activeTimers.filter { ids.contains($0.key) }
        legacyTimers = legacyTimers.filter { ids.contains($0.key) }
        status = status.filter { ids.contains($0.key) }
        for id in ids {
            let candidates = projects[id] ?? []
            // A PID with no session can only inherit the old process-wide timer when no file overrides exist.
            guard candidates.count == 1 || (candidates.isEmpty && overrides.isEmpty) else {
                activeTimers.removeValue(forKey: id); continue
            }
            let target = candidates.first
            let schedule = schedule(for: target)
            let previous = activeTimers[id]
            guard previous?.target == target, previous?.minutes == schedule.minutes, let due = previous?.due else {
                activeTimers[id] = (target, schedule.minutes, now + schedule.seconds)
                continue
            }
            if schedule.enabled && now >= due && hasAccess() {
                activeTimers[id]?.due = now + schedule.seconds
                save(id, target: target, manual: false)
            }
        }
    }

    private func setStatus(_ text: String, for pid: pid_t, target: StudioSaveTarget?) {
        status[pid] = (target, text)
        if selected?.pid == pid, target == nil || (selected?.session == target?.session && selected?.origin == target?.origin) {
            message.stringValue = text
        }
    }

    private func save(_ pid: pid_t, target: StudioSaveTarget?, manual: Bool) {
        guard pending.insert(pid).inserted else { return }
        queue.async {
            let (outcome, receipt) = self.performSave(pid, target, manual)
            DispatchQueue.main.async {
                self.setStatus(outcome.title(self.english), for: pid, target: target)
                if outcome == .permission, manual && target == self.selected { self.requestAccess() }
                if outcome == .busy && !manual && self.activeTimers[pid]?.target == target {
                    self.activeTimers[pid]?.due = self.uptime() + 10
                }
                guard let receipt else { self.pending.remove(pid); return }
                self.queue.asyncAfter(deadline: .now() + 1.0) {
                    let confirmed = receipt.confirmed()
                    DispatchQueue.main.async {
                        self.pending.remove(pid)
                        let text = confirmed ? SaveResult.confirmed.title(self.english) + " · " + Date().formatted(date: .omitted,time: .standard)
                                             : SaveResult.unconfirmed.title(self.english)
                        self.setStatus(text, for: pid, target: target)
                    }
                }
            }
        }
    }

    func show(studio pid: pid_t?, identity: String? = nil, english: Bool) {
        if let window, window.isVisible, self.english == english {
            reloadProjects(preferred: pid, identity: identity, initial: selected == nil)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        legacyHostSelected = pid.map(hasLegacyTimer) ?? false
        self.english = english
        defaultSchedule = AutoSaveSchedule(settings)
        scope = .unavailable
        drafts.removeAll()
        let w = window ?? PandaKitWindow(size: NSSize(width: 510, height: 330), minimum: NSSize(width: 510, height: 330))
        if window == nil { w.center() }
        window = w
        w.title = english ? "PandaKit · AutoSave" : "PandaKit · 自动保存"
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 13
        stack.edgeInsets = NSEdgeInsets(top:20,left:22,bottom:20,right:22)
        projectPicker.identifier = .init("runningProjects")
        projectPicker.target = self
        projectPicker.action = #selector(selectProject)
        projectPicker.setAccessibilityLabel(english ? "Current project" : "当前项目")
        let refresh = NSButton(title: english ? "Refresh" : "刷新", target: self, action: #selector(refreshProjects))
        stack.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: english ? "Current project" : "当前项目"), projectPicker, refresh]))
        enabled = NSButton(checkboxWithTitle: english ? "Enable timed project saving" : "启用项目定时保存", target:nil, action:nil)
        stack.addArrangedSubview(enabled)
        amount = NSTextField(string: "")
        amount.target = self
        amount.action = #selector(confirmSettings)
        amount.cell?.sendsActionOnEndEditing = false
        amount.widthAnchor.constraint(equalToConstant:64).isActive = true
        unit = NSPopUpButton(); unit.addItems(withTitles:english ? ["Minutes","Hours"] : ["分钟","小时"])
        stack.addArrangedSubview(NSStackView(views:[NSTextField(labelWithString: english ? "Every" : "每"),amount,unit]))
        hint = NSTextField(wrappingLabelWithString:"")
        hint.preferredMaxLayoutWidth = 408; stack.addArrangedSubview(hint)
        message = NSTextField(wrappingLabelWithString:"")
        message.preferredMaxLayoutWidth = 408; stack.addArrangedSubview(message)
        nowButton.title = english ? "Save project now" : "立即保存项目"
        nowButton.target = self; nowButton.action = #selector(saveNow); nowButton.bezelStyle = .rounded
        openButton.title = english ? "Open current project" : "打开当前项目"
        openButton.target = self; openButton.action = #selector(openProject); openButton.bezelStyle = .rounded
        let buttons = NSStackView(views:[nowButton, openButton])
        if !hasAccess() {
            buttons.addArrangedSubview(NSButton(title:english ? "Allow access…" : "授权辅助功能…",target:self,action:#selector(requestAccess)))
        }
        stack.addArrangedSubview(buttons)
        selected = nil
        w.showForm(stack)
        let cancel = NSButton(title: english ? "Cancel" : "取消", target: w, action: #selector(NSWindow.performClose(_:)))
        cancel.keyEquivalent = "\u{1b}"
        confirm = NSButton(title: english ? "OK" : "确定", target: self, action: #selector(confirmSettings))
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
        reloadProjects(preferred: pid, identity: identity, initial: true)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    private func reloadProjects(preferred pid: pid_t? = nil, identity: String? = nil, initial: Bool = false) {
        let previous = selected
        projects = runningProjects(pid ?? previous?.pid)
        if let pid {
            let matches = projects.filter { $0.pid == pid && (identity == nil || $0.identity == identity) }
            selected = matches.count == 1 ? matches[0] : nil
        } else if let previous {
            selected = projects.first { $0 == previous }
        } else if initial {
            selected = projects.first
        }
        projectPicker.removeAllItems()
        if selected == nil {
            projectPicker.addItem(withTitle: projects.isEmpty ? (english ? "No running projects" : "没有运行中的项目") : (english ? "Choose a project" : "请选择项目"))
            projectPicker.lastItem?.isEnabled = false
        }
        for (index, target) in projects.enumerated() {
            let name = target.origin?.lastPathComponent ?? (english ? "Untitled" : "未命名")
            let item = NSMenuItem(title: name + " · " + String(target.pid), action: nil, keyEquivalent: "")
            item.representedObject = index
            item.toolTip = target.origin?.path
            projectPicker.menu?.addItem(item)
            if target == selected { projectPicker.select(item) }
        }
        projectPicker.isEnabled = !projects.isEmpty
        updateProjectControls()
        if previous != nil && selected == nil { message.stringValue = SaveResult.changed.title(english) }
    }

    private func updateProjectControls() {
        nowButton.isEnabled = selected != nil
        openButton.isEnabled = selected != nil
        let next: Scope = selected.map(Scope.project) ?? (projects.isEmpty ? .defaults : .unavailable)
        let legacy = selected.map { hasLegacyTimer($0.pid) } ?? false
        if scope != next || legacyHostSelected != legacy {
            if scope != .unavailable && !legacyHostSelected {
                drafts[scope] = Draft(enabled: enabled.state == .on, amount: amount.currentEditor()?.string ?? amount.stringValue,
                                      unit: unit.indexOfSelectedItem)
            }
            if amount.currentEditor() != nil { window?.makeFirstResponder(nil) }
            scope = next
            let schedule = schedule(for: selected)
            let draft = drafts[next]
            enabled.state = (draft?.enabled ?? schedule.enabled) ? .on : .off
            amount.stringValue = draft?.amount ?? schedule.amountText
            unit.selectItem(at: draft?.unit ?? (schedule.unit == "hours" ? 1 : 0))
        }
        legacyHostSelected = legacy
        if let selected { legacyTimers[selected.pid] = legacyHostSelected }
        let editable = scope == .defaults || (selected?.settingsKey != nil && !legacyHostSelected)
        for control in [enabled as NSControl, amount, unit, confirm] { control.isEnabled = editable }
        enabled.title = scope == .defaults ? (english ? "Enable default timed saving" : "启用默认定时保存")
                                           : (english ? "Enable timed project saving" : "启用项目定时保存")
        if legacyHostSelected {
            let settings = AutoSaveSchedule(self.settings)
            enabled.state = settings.enabled ? .on : .off
            amount.stringValue = settings.amountText
            unit.selectItem(at: settings.unit == "hours" ? 1 : 0)
            hint.stringValue = english ? "The installed Studio AutoSave extension controls this timer. Change its interval in Studio’s File menu." : "此窗口由 Studio 的自动保存扩展计时。请在 Studio 的「文件」菜单中调整间隔。"
        } else if scope == .defaults {
            hint.stringValue = english ? "These defaults apply to projects without their own schedule." : "尚未单独设置定时保存的项目使用此默认值。"
        } else if selected?.settingsKey == nil {
            hint.stringValue = english ? "Select a saved 3MF project to set its timer." : "请选择已保存的 3MF 项目来设置定时保存。"
        } else {
            hint.stringValue = english ? "This schedule applies to the selected project. AutoSave waits during dialogs or text entry." : "此设置仅用于当前所选项目。有对话框或正在输入文字时会推迟保存。"
        }
        if let selected, let result = status[selected.pid], result.target == nil || result.target == selected {
            message.stringValue = result.text
        } else {
            message.stringValue = hasAccess() ? (english ? "Ready" : "就绪") : SaveResult.permission.title(english)
        }
    }

    @objc private func refreshProjects() { reloadProjects() }
    @objc private func selectProject() {
        guard let index = projectPicker.selectedItem?.representedObject as? Int, projects.indices.contains(index) else { return }
        selected = projects[index]
        updateProjectControls()
    }

    private func currentTarget() -> StudioSaveTarget? {
        guard let target = selected else { return nil }
        reloadProjects()
        return selected == target ? target : nil
    }

    @objc private func openProject() {
        guard let target = currentTarget() else { return }
        if let error = focusProject(target) {
            message.stringValue = error.title(english)
            if error == .permission { requestAccess() }
        }
    }
    @objc private func requestAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
    @objc private func saveNow() {
        guard let target = currentTarget() else { return }
        save(target.pid, target: target, manual: true)
    }
    @objc private func confirmSettings() {
        let edited = scope
        reloadProjects()
        guard scope == edited, confirm.isEnabled else {
            message.stringValue = SaveResult.changed.title(english)
            return
        }
        let unitName = unit.indexOfSelectedItem == 1 ? "hours" : "minutes"
        var seconds: Double = 0
        let input = amount.currentEditor()?.string ?? amount.stringValue
        guard BSIntervalSeconds(input, unitName, &seconds) else {
            message.stringValue = english ? "Choose an interval from 1 minute to 30 days." : "请输入 1 分钟至 30 天内的间隔。"
            amount.selectText(nil)
            return
        }
        let next = AutoSaveSchedule(enabled: enabled.state == .on, amount: seconds / (unitName == "hours" ? 3600 : 60), unit: unitName)
        let turningOn = next.enabled && !schedule(for: selected).enabled
        do {
            if case let .project(project) = edited, let key = project.settingsKey {
                var updated = try storedOverrides()
                updated[key] = next
                let data = try JSONEncoder().encode(updated)
                try fileManager.createDirectory(at: projectSettingsPath.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: projectSettingsPath, options: .atomic)
                overrides = updated
            } else if edited == .defaults {
                try writeDefaults(next)
            } else { return }
            tick()
            window?.close()
            if turningOn && !hasAccess() { requestAccess() }
        } catch { message.stringValue = error.localizedDescription }
    }

    private func writeDefaults(_ next: AutoSaveSchedule) throws {
        var s = settings
        s["unit"] = next.unit; s["amount"] = next.amount; s["seconds"] = next.seconds; s["enabled"] = next.enabled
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
    }
}
