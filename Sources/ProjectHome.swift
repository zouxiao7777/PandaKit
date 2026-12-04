import AppKit
import UniformTypeIdentifiers

final class ProjectHome: NSObject {
    private(set) var window: NSWindow?
    private let picker = NSPopUpButton()
    private let heading = NSTextField(labelWithString: "PandaKit")
    private let label = NSTextField(labelWithString: "")
    private let openButton = NSButton()
    private let reloadButton = NSButton()
    private let updateButton = NSButton()
    private let sourcePicker = NSPopUpButton(frame: .zero, pullsDown: true)
    private let aboutButton = NSButton()
    private let permissionsButton = NSButton()
    private let dependenciesButton = NSButton()
    private let languagePicker = NSPopUpButton(frame:.zero,pullsDown:false)
    @MainActor private lazy var permissions: SystemPermissions = {
        let controller=SystemPermissions()
        controller.statusChanged={ [weak self] in self?.refreshPermissionTint() }
        return controller
    }()
    private let actions = NSStackView()
    private var groupLabels = [NSTextField]()
    private var toolButtons = [NSButton]()
    private var projects = [StudioProject]()
    private enum Choice: Equatable {
        case running(String), file(URL), browse, create
    }
    private let history = RecentProjects(defaults: .standard,
        studioConfig: SessionPresets.support.appendingPathComponent("BambuStudio.conf"))
    private var selection: Choice?
    private var selectedFile: URL?
    private var pendingLaunch: Task<Void, Never>?
    private var opening: Bool { pendingLaunch != nil }
    private(set) var english = false
    var showDependencies: (() -> Void)?
    var beforeColorTool: ((@escaping () -> Void) -> Void)?
    var checkUpdates: (() -> Void)?
    var showAbout: (() -> Void)?
    var selectLanguage: ((InterfaceLanguage) -> Void)?
    var invoke: ((Tool, StudioProject?) -> Void)?

    private func t(_ zh: String, _ en: String) -> String { english ? en : zh }

    func show(english: Bool, preferred: pid_t?) {
        self.english = english
        if window == nil { build() }
        updateLanguage(english)
        refresh(preferred: preferred)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 404),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.collectionBehavior.insert(.fullScreenNone)
        let backdrop = HomeBackdrop(frame: w.contentView!.bounds)
        w.contentView = backdrop
        w.title = "PandaKit"
        heading.font = .systemFont(ofSize: 26, weight: .semibold)
        let mark = NSImageView()
        mark.image = pandaKitMark(side: 42)
        let brand = NSStackView(views: [mark, heading])
        brand.spacing = 12
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        picker.autoenablesItems = false
        picker.target = self
        picker.action = #selector(selected)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        picker.lineBreakMode = .byTruncatingMiddle
        reloadButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        reloadButton.title = ""
        reloadButton.imagePosition = .imageOnly
        reloadButton.target = self
        reloadButton.action = #selector(reload)
        openButton.title = ""
        openButton.imagePosition = .imageOnly
        openButton.image = studioLaunchIcon()
        openButton.target = self
        openButton.action = #selector(openInStudio)
        let row = NSStackView(views: [picker, reloadButton, openButton])
        actions.orientation = .vertical
        actions.alignment = .leading
        actions.spacing = 14
        for group in Tool.Group.allCases {
            let groupLabel = NSTextField(labelWithString: "")
            groupLabel.font = .systemFont(ofSize: 13, weight: .semibold)
            groupLabels.append(groupLabel)
            let buttons = NSStackView()
            for tool in group.tools {
                let button = NSButton(title: "", target: self, action: #selector(choose(_:)))
                button.identifier = .init(tool.rawValue)
                button.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil)
                button.imagePosition = .imageLeading
                buttons.addArrangedSubview(button)
                toolButtons.append(button)
            }
            let block = NSStackView(views: [groupLabel, buttons])
            block.orientation = .vertical
            block.alignment = .leading
            block.spacing = 5
            actions.addArrangedSubview(block)
        }
        let section = NSStackView(views: [label, row, actions])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 7
        section.setCustomSpacing(18, after: row)
        for button in [permissionsButton,dependenciesButton,updateButton,aboutButton] {
            button.isBordered = false
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.imagePosition = .imageLeading
            button.contentTintColor = .secondaryLabelColor
            button.target = self
        }
        dependenciesButton.action = #selector(openDependencies)
        dependenciesButton.image = NSImage(systemSymbolName:"shippingbox",accessibilityDescription:nil)
        permissionsButton.image = NSImage(systemSymbolName:"lock.shield",accessibilityDescription:nil)
        permissionsButton.action = #selector(addPermissions)
        updateButton.image = NSImage(systemSymbolName:"arrow.down.circle",accessibilityDescription:nil)
        updateButton.action = #selector(checkForUpdates)
        sourcePicker.isHidden = BuildVariant.current == .preview
        updateButton.isHidden = sourcePicker.isHidden
        sourcePicker.isBordered = false
        sourcePicker.font = updateButton.font
        sourcePicker.contentTintColor = .secondaryLabelColor
        sourcePicker.autoenablesItems = false
        sourcePicker.target = self
        sourcePicker.action = #selector(changeUpdateSource)
        aboutButton.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        aboutButton.action = #selector(openAbout)
        languagePicker.isBordered = false
        languagePicker.contentTintColor = .secondaryLabelColor
        languagePicker.font = permissionsButton.font
        (languagePicker.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        let globe=NSImage(systemSymbolName:"globe",accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(pointSize:12,weight:.medium))
        for (title,language) in [("简体中文",InterfaceLanguage.chinese),("English",.english)] {
            languagePicker.addItem(withTitle:title)
            languagePicker.lastItem?.representedObject=language.rawValue
            languagePicker.lastItem?.image=globe
        }
        languagePicker.target=self
        languagePicker.action = #selector(changeHomeLanguage)
        for view: NSView in [brand, section, dependenciesButton, permissionsButton, languagePicker, updateButton, sourcePicker, aboutButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(view)
        }
        NSLayoutConstraint.activate([
            brand.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 30),
            brand.centerYAnchor.constraint(equalTo: backdrop.topAnchor, constant: HomeBackdrop.headerHeight / 2),
            section.leadingAnchor.constraint(equalTo: brand.leadingAnchor),
            section.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -30),
            section.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: HomeBackdrop.headerHeight + 20),
            row.widthAnchor.constraint(equalTo: section.widthAnchor),
            reloadButton.widthAnchor.constraint(equalToConstant: 32),
            openButton.widthAnchor.constraint(equalToConstant: 44),
            permissionsButton.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 18),
            dependenciesButton.leadingAnchor.constraint(equalTo:permissionsButton.leadingAnchor),
            dependenciesButton.bottomAnchor.constraint(equalTo:permissionsButton.topAnchor,constant:-7),
            languagePicker.leadingAnchor.constraint(equalTo: permissionsButton.trailingAnchor, constant: 10),
            languagePicker.centerYAnchor.constraint(equalTo: permissionsButton.centerYAnchor),
            updateButton.leadingAnchor.constraint(equalTo: languagePicker.trailingAnchor,constant:10),
            updateButton.centerYAnchor.constraint(equalTo: permissionsButton.centerYAnchor),
            sourcePicker.leadingAnchor.constraint(equalTo: updateButton.trailingAnchor, constant: 4),
            sourcePicker.centerYAnchor.constraint(equalTo: updateButton.centerYAnchor),
            permissionsButton.centerYAnchor.constraint(equalTo: aboutButton.centerYAnchor),
            aboutButton.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -18),
            aboutButton.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -12)
        ])
        window = w
        let events=NotificationCenter.default
        events.addObserver(self,selector:#selector(refreshPermissionTint),name:NSWindow.didBecomeKeyNotification,object:w)
        events.addObserver(self,selector:#selector(refreshPermissionTint),name:NSApplication.didBecomeActiveNotification,object:NSApp)
        events.addObserver(self,selector:#selector(refreshDependencies),name:NSWindow.didBecomeKeyNotification,object:w)
        events.addObserver(self,selector:#selector(recordingAccessChanged(_:)),name:.pandaKitRecordingAccess,object:nil)
        w.center()
    }

    private func studioLaunchIcon() -> NSImage {
        let workspace=NSWorkspace.shared
        let icon=studioBundleIDs.lazy.compactMap { workspace.urlForApplication(withBundleIdentifier:$0) }.first
            .map { workspace.icon(forFile:$0.path) } ?? NSImage(systemSymbolName:"app",accessibilityDescription:nil)
        return NSImage(size:NSSize(width:30,height:18),flipped:false) { _ in
            icon?.draw(in:NSRect(x:0,y:0,width:18,height:18))
            let arrow=NSBezierPath()
            arrow.lineWidth=1.6
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.move(to:NSPoint(x:20,y:6))
            arrow.line(to:NSPoint(x:27,y:13))
            arrow.move(to:NSPoint(x:21,y:13))
            arrow.line(to:NSPoint(x:27,y:13))
            arrow.line(to:NSPoint(x:27,y:7))
            NSColor.labelColor.setStroke()
            arrow.stroke()
            return true
        }
    }

    @MainActor @objc private func recordingAccessChanged(_ note:Notification) {
        if let allowed=note.object as? Bool { permissions.recordScreenAccess(allowed) }
    }

    @MainActor @objc private func refreshPermissionTint() {
        let state=permissions.currentAccess()
        let missing=[state.accessibility ? nil : t("辅助功能","Accessibility"),
                     state.recording == false ? t("录屏","Screen Recording") : nil].compactMap { $0 }
        let color:NSColor=missing.isEmpty ? .secondaryLabelColor : .systemRed
        permissionsButton.contentTintColor=color
        let granted=state.accessibility && state.recording == true
        let title=granted ? t("已完成系统授权","Permissions granted") : t("添加系统授权","App permissions")
        permissionsButton.attributedTitle=NSAttributedString(string:title,
            attributes:[.foregroundColor:color,.font:permissionsButton.font ?? NSFont.systemFont(ofSize:12)])
        permissionsButton.setAccessibilityLabel(title)
        let help: String
        if granted { help=t("两项权限均已授权","Both permissions are enabled") }
        else if missing.isEmpty { help=t("检查录屏授权状态","Check Screen Recording access") }
        else { help=t("待授权 · ","Needs access · ")+missing.joined(separator:"、") }
        permissionsButton.setAccessibilityHelp(help)
        permissionsButton.toolTip=help
    }

    @MainActor @objc private func addPermissions() {
        if let window { permissions.show(for:window,english:english) }
    }

    @objc func refreshDependencies() {
        let builtin = ModelEngine.current == .builtin
        let installed = builtin || BlenderRuntime.installed() != nil
        let color: NSColor = installed ? .secondaryLabelColor : .systemRed
        let title = builtin ? t("配色引擎 · 内置","Color engine · Built-in") : installed ? t("依赖检查 · Blender 已安装","Dependency check · Blender installed") :
            t("依赖检查 · 缺少 Blender","Dependency check · Blender missing")
        dependenciesButton.contentTintColor = color
        dependenciesButton.attributedTitle = NSAttributedString(string:title, attributes:[.foregroundColor:color,.font:dependenciesButton.font ?? .systemFont(ofSize:12)])
        dependenciesButton.setAccessibilityLabel(title)
    }
    @objc private func openDependencies() { showDependencies?() }

    @objc private func changeHomeLanguage() {
        guard let raw=languagePicker.selectedItem?.representedObject as? String, let language=InterfaceLanguage(rawValue:raw) else{return}
        selectLanguage?(language)
    }

    @objc private func changeUpdateSource() {
        guard let raw = sourcePicker.selectedItem?.representedObject as? String,
              let source = UpdateSource(rawValue: raw) else { return }
        UpdateSource.selected = source
        refreshUpdateSources()
    }

    private func refreshUpdateSources() {
        let title = t("下载源", "Source")
        sourcePicker.removeAllItems()
        sourcePicker.addItem(withTitle: title)
        for source in UpdateSource.allCases {
            sourcePicker.addItem(withTitle: source.title(english: english))
            sourcePicker.lastItem?.representedObject = source.rawValue
            sourcePicker.lastItem?.state = source == UpdateSource.selected ? .on : .off
        }
        sourcePicker.toolTip = title + " · " + UpdateSource.selected.title(english: english)
        sourcePicker.setAccessibilityLabel(sourcePicker.toolTip)
    }

    @objc private func checkForUpdates() { checkUpdates?() }

    @objc private func openAbout() { showAbout?() }

    func updateLanguage(_ value: Bool) {
        english = value
        label.stringValue = t("选择一个3MF项目", "Select a 3MF project")
        languagePicker.selectItem(at:english ? 1 : 0)
        languagePicker.toolTip=t("切换语言","Switch language")
        languagePicker.setAccessibilityLabel(languagePicker.toolTip)
        MainActor.assumeIsolated { refreshPermissionTint() }
        refreshDependencies()
        refreshUpdateSources()
        updateButton.title=t("检查更新","Check for Updates")
        updateButton.toolTip=t("从 GitHub 检查并安装新版 PandaKit","Check GitHub for a new version of PandaKit")
        aboutButton.title = t("关于 PandaKit", "About PandaKit")
        picker.setAccessibilityLabel(label.stringValue)
        reloadButton.toolTip = t("刷新列表", "Refresh list")
        reloadButton.setAccessibilityLabel(reloadButton.toolTip)
        openButton.toolTip = t("在BambuStudio打开", "Open in Bambu Studio")
        openButton.setAccessibilityLabel(openButton.toolTip)
        for (label, group) in zip(groupLabels, Tool.Group.allCases) { label.stringValue = group.title(english: english) }
        for (button, tool) in zip(toolButtons, Tool.Group.allCases.flatMap(\.tools)) {
            button.title = tool.title(english: english).replacingOccurrences(of:"…",with:"")
        }
    }

    private func item(_ title: String, choice: Choice? = nil, path: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.representedObject = choice
        item.isEnabled = choice != nil
        item.toolTip = path
        return item
    }

    @objc private func selected() {
        guard let choice = picker.selectedItem?.representedObject as? Choice else { return }
        switch choice {
        case .browse:
            selectCurrentItem()
            browseForFile { self.selectFile($0) }
        case .create:
            selectCurrentItem()
            launch(file: nil, bringStudioForward: true)
        case .running, .file:
            selection = choice
            selectedFile = currentFile
            openButton.isEnabled = true
        }
    }

    private var currentFile: URL? {
        switch selection {
        case .running(let id): return projects.first { $0.identity == id }?.origin
        case .file(let file): return file
        default: return nil
        }
    }

    private func selectCurrentItem() {
        if let selection, let item = picker.itemArray.first(where: { $0.representedObject as? Choice == selection }) {
            picker.select(item)
        } else {
            // Command rows never become the closed popup's title, even on first launch.
            let placeholder = picker.itemArray.first(where: { $0.isHidden }) ?? item("")
            placeholder.title = currentFile?.deletingPathExtension().lastPathComponent ?? t("请选择项目", "Choose a project")
            if placeholder.menu == nil {
                placeholder.isHidden = true
                picker.menu?.insertItem(placeholder, at: 0)
            }
            picker.select(placeholder)
        }
        openButton.isEnabled = selection != nil && !opening
    }

    @objc private func reload() { refresh(preferred: nil) }

    func refresh(preferred: pid_t?) {
        guard window != nil, !opening else { return }
        updateRunningProjects(preferred: preferred)
        let recent = history.list()
        if case .running(let id) = selection, !projects.contains(where: { $0.identity == id }) {
            selection = RecentProjects.file(selectedFile).map(Choice.file)
        }
        if case .file(let url) = selection {
            if let project = runningProject(for: url) { selection = .running(project.identity) }
            else if RecentProjects.file(url) == nil { selection = nil }
        }
        if selection == nil {
            selection = projects.first.map { .running($0.identity) } ?? recent.first.map(Choice.file)
        }
        selectedFile = currentFile

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: t("当前运行中的项目", "Currently running projects")))
        for project in projects {
            let title = project.origin == nil ? t("未命名", "Untitled") : project.title
            menu.addItem(item(title + " · " + String(project.pid), choice: .running(project.identity), path: project.origin?.path))
        }
        if projects.isEmpty { menu.addItem(item(t("没有运行中的项目", "No running projects"))) }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: t("最近打开的项目", "Recently opened projects")))
        for url in recent {
            var name = url.deletingPathExtension().lastPathComponent
            if recent.contains(where: { $0 != url && $0.lastPathComponent == url.lastPathComponent }) {
                name += " · " + url.deletingLastPathComponent().lastPathComponent
            }
            menu.addItem(item(name, choice: .file(url), path: url.path))
        }
        if recent.isEmpty { menu.addItem(item(t("暂无最近项目", "No recent projects"))) }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: t("其他", "Other")))
        menu.addItem(item(t("打开其他3MF项目…", "Open another 3MF project…"), choice: .browse))
        menu.addItem(item(t("新建项目", "New project"), choice: .create))
        picker.menu = menu
        selectCurrentItem()
    }

    private func updateRunningProjects(preferred: pid_t?) {
        let previous = projects
        projects = StudioProject.running(lastActive: preferred, all: true, forImport: true)
        // A first save gives an untitled project a new identity in the same Studio session.
        if case .running(let id) = selection,
           let old = previous.first(where: { $0.identity == id }),
           let current = projects.first(where: { $0.pid == old.pid && $0.session == old.session }) {
            selection = .running(current.identity)
            selectedFile = current.origin
        }
    }

    private func runningProject(for url: URL) -> StudioProject? {
        projects.first { $0.origin?.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL.resolvingSymlinksInPath() }
    }

    private func selectFile(_ url: URL) {
        guard let file = RecentProjects.file(url) else { missingFile(); return }
        _ = history.list(used: file)
        selection = .file(file)
        refresh(preferred: nil)
    }

    private func missingFile() {
        NSApp.presentError(Failure(t("找不到这个 3MF 项目，请重新选择。", "This 3MF project could not be found. Choose another file.")))
        refresh(preferred: nil)
    }

    func bind(studio: pid_t, identity: String?) {
        if let pendingLaunch {
            pendingLaunch.cancel()
            self.pendingLaunch = nil
            enableControls(true)
        }
        let matches = StudioProject.running(lastActive: studio, all: true, forImport: true).filter { $0.pid == studio }
        let match = matches.first { $0.identity == identity }
            ?? matches.first { selection == .running($0.identity) } ?? matches.first
        if let match { remember(match) }
        refresh(preferred: studio)
    }

    private func remember(_ project: StudioProject) {
        selection = .running(project.identity)
        selectedFile = project.origin
        if let origin = project.origin { _ = history.list(used: origin) }
    }

    func withProject(_ perform: @escaping (StudioProject?) -> Void) {
        resolveSelection(bringStudioForward: false, perform: perform)
    }

    @objc private func openInStudio() { resolveSelection(bringStudioForward: true) { _ in } }

    private func resolveSelection(bringStudioForward: Bool, perform: @escaping (StudioProject?) -> Void) {
        guard !opening else { return }
        updateRunningProjects(preferred: nil)
        let file: URL?
        let running: StudioProject?
        switch selection {
        case .running(let id):
            file = selectedFile
            running = projects.first { $0.identity == id } ?? file.flatMap(runningProject)
        case .file(let url):
            file = url
            running = runningProject(for: url)
        default:
            perform(nil)
            return
        }
        if let running {
            remember(running)
            refresh(preferred: running.pid)
            if bringStudioForward { foreground(running) }
            perform(running)
        } else if let file = RecentProjects.file(file) {
            launch(file: file, bringStudioForward: bringStudioForward) { perform($0) }
        } else if file != nil { missingFile() }
        else { show(english: english, preferred: nil) }
    }

    private func foreground(_ project: StudioProject) {
        guard let app = NSRunningApplication(processIdentifier: project.pid), isStudio(app) else { return }
        app.unhide()
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        app.activate()
        guard AXIsProcessTrusted() else { return }
        let studio = AXUIElementCreateApplication(project.pid)
        AXUIElementSetMessagingTimeout(studio, 0.2)
        AXUIElementSetAttributeValue(studio, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let windows = axValue(studio, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let window = windows.first {
            let title = (axValue($0, kAXTitleAttribute) as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "* "))
            return title == project.title
        } ?? windows.first
        if let window {
            if axValue(window, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
    }

    @objc private func choose(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue, let tool = Tool(rawValue: id) else { return }
        let open = { self.withProject { self.invoke?(tool, $0) } }
        if (tool == .importModel || tool == .edit), let beforeColorTool { beforeColorTool(open) }
        else { open() }
    }

    @objc func openFile() { browseForFile { self.openProject($0) } }

    private func browseForFile(_ select: @escaping (URL) -> Void) {
        guard let window, !opening else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "3mf")!]
        panel.beginSheetModal(for: window) { result in
            if result == .OK, let url = panel.url { select(url) }
        }
    }

    func openProject(_ url: URL) {
        guard !opening else { return }
        guard let file = RecentProjects.file(url) else { missingFile(); return }
        selection = .file(file)
        resolveSelection(bringStudioForward: false) { _ in }
    }

    private func launch(file: URL?, bringStudioForward: Bool, ready: ((StudioProject) -> Void)? = nil) {
        guard !opening else { return }
        guard let studio = studioBundleIDs.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first else {
            NSApp.presentError(Failure(t("没有找到 Bambu Studio。", "Bambu Studio could not be found.")))
            return
        }
        picker.removeAllItems()
        picker.addItem(withTitle: file.map { t("正在打开 ", "Opening ") + $0.lastPathComponent } ?? t("正在新建项目…", "Creating project…"))
        enableControls(false)
        let previousPIDs = Set(studioProcesses())
        pendingLaunch = Task { @MainActor in
            do {
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                let app: NSRunningApplication
                if let file {
                    app = try await NSWorkspace.shared.open([file], withApplicationAt: studio, configuration: config)
                } else {
                    app = try await NSWorkspace.shared.openApplication(at: studio, configuration: config)
                }
                let project = try await waitForProject(file: file, app: app, previousPIDs: previousPIDs)
                try Task.checkCancellation()
                remember(project)
                finishLaunch(preferred: project.pid)
                if bringStudioForward { foreground(project) }
                else { window?.makeKeyAndOrderFront(nil); NSApp.activate() }
                ready?(project)
            } catch {
                guard !Task.isCancelled else { return }
                finishLaunch(preferred: nil)
                NSApp.presentError(error)
            }
        }
    }

    private func enableControls(_ enabled: Bool) {
        picker.isEnabled = enabled
        reloadButton.isEnabled = enabled
        openButton.isEnabled = enabled && selection != nil
        for button in toolButtons { button.isEnabled = enabled }
    }

    private func finishLaunch(preferred: pid_t?) {
        pendingLaunch = nil
        enableControls(true)
        refresh(preferred: preferred)
    }

    @MainActor
    private func waitForProject(file: URL?, app: NSRunningApplication, previousPIDs: Set<pid_t>) async throws -> StudioProject {
        var requestedBuildPlate = false
        for _ in 0..<120 {
            try Task.checkCancellation()
            let candidates = StudioProject.running(lastActive: app.processIdentifier, all: true, forImport: true)
            if let file {
                if let match = candidates.first(where: { $0.origin?.standardizedFileURL.resolvingSymlinksInPath() == file }) {
                    return match
                }
            } else if app.isFinishedLaunching, !previousPIDs.contains(app.processIdentifier),
                      let blank = candidates.first(where: { $0.pid == app.processIdentifier && $0.origin == nil }) {
                // A fresh Studio already owns an untitled project. Its New command also
                // switches from Studio's welcome tab to the build plate when accessible.
                if requestedBuildPlate || !startNewProject(in: blank.pid) { return blank }
                requestedBuildPlate = true
            }
            if file == nil && app.isTerminated {
                throw Failure(t("Bambu Studio 在新建项目时退出了，请重试。", "Bambu Studio quit while creating the project. Please try again."))
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw Failure(t("Studio 尚未报告这个项目。待项目载入后刷新列表。", "Studio has not reported this project yet. Refresh after the project loads."))
    }

    // Only invoke File > New in the fresh Studio instance, never in a user's existing project.
    private func startNewProject(in pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        let windows = axValue(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard !windows.contains(where: { axValue($0, kAXModalAttribute) as? Bool == true }),
              let bar = axValue(app, kAXMenuBarAttribute),
              let menus = axValue(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return false }
        for menu in menus {
            guard let sub = (axValue(menu, kAXChildrenAttribute) as? [AXUIElement])?.first,
                  let items = axValue(sub, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            if let new = items.first(where: {
                (axValue($0, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "n" &&
                    axValue($0, kAXMenuItemCmdModifiersAttribute) as? Int == 0
            }) { return AXUIElementPerformAction(new, kAXPressAction as CFString) == .success }
        }
        return false
    }
}
