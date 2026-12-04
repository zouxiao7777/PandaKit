import AppKit
import Sparkle

func pandaKitMark(side: CGFloat) -> NSImage? {
    guard let mark = Bundle.main.image(forResource: "PandaKitMark")?.copy() as? NSImage else { return nil }
    mark.size = NSSize(width: side, height: side)
    mark.isTemplate = false
    return mark
}

@MainActor final class Launcher: NSObject, NSApplicationDelegate {
    private var exports = [UUID: PrintCheckWindow]()
    private var printCheck: PrintCheckWindow?
    private let home = ProjectHome()
    private var updates: PandaKitUpdates?
    private lazy var dependencies: BlenderDependencies = {
        let panel = BlenderDependencies()
        panel.statusChanged = { [weak self] in self?.home.refreshDependencies() }
        return panel
    }()
    private let editor = ColorEditorWindow()
    private var routedAtLaunch = false
    private let autoSave: AutoSave = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AutoSave(support: BuildVariant.current == .preview ? support.appendingPathComponent("PandaKit Preview") : support)
    }()
    private var about: NSWindow?
    private let pandaQuote = NSTextField(wrappingLabelWithString: "")
    private let pandaStory = NSTextField(wrappingLabelWithString: "")
    private var status: NSStatusItem!
    private var lastStudio: pid_t?
    private var floatingEnabled: Bool { UserDefaults.standard.object(forKey: "floatingTools") as? Bool ?? true }
    private lazy var floating = FloatingTools { [unowned self] tool, window in
        self.open(tool, studio: window.pid, object: nil)
    }
    private var english: Bool { InterfaceLanguage.current == .english }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: ModelEngine.key) == nil {
            let previous = defaults.persistentDomain(forName: ModelEngine.domain) ?? [:]
            let legacyKeys = ["workspaceProjectHistory", InterfaceLanguage.preference, "toolbarAnchor",
                              "toolbarCollapsed", "floatingTools", "updateDownloadSource"]
            let upgrading = legacyKeys.contains { previous[$0] != nil } && BlenderRuntime.installed() != nil
            defaults.set(ModelEngine.resolve(saved: nil, upgrading: upgrading).rawValue, forKey: ModelEngine.key)
        }
        let args = Array(CommandLine.arguments.dropFirst())
        lastStudio = currentStudio()
        if BuildVariant.current == .standard { NSApp.servicesProvider = self }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = BuildVariant.current.name
        status.button?.image = pandaKitMark(side: 18)
        status.button?.imagePosition = .imageLeading
        status.button?.setAccessibilityLabel("PandaKit")
        status.autosaveName = "PandaKit"
        floating.projectAutoSaveMinutes = { [weak self] pid in self?.autoSave.intervalMinutes(for: pid) }
        autoSave.start()
        if !args.contains("--export") {
            startUpdates()
        }
        home.checkUpdates = { [weak self] in self?.startUpdates(); self?.updates?.updater.checkForUpdates() }
        refreshMenu()
        home.showDependencies = { [weak self] in guard let self else { return }; dependencies.show(english:english) }
        editor.showDependencies = home.showDependencies
        home.beforeColorTool = { [weak self] action in self?.withBlender(action) }
        home.selectLanguage = { [weak self] in self?.setInterfaceLanguage($0) }
        home.showAbout = { [weak self] in self?.showAbout() }
        home.invoke = { [weak self] tool, project in self?.open(tool, studio: project?.pid, object: nil, identity: project?.identity) }
        SessionPresets.observe { [weak self] in
            guard let editor=self?.editor,editor.ready,editor.importing,!editor.saving else { return }
            editor.colors.retryMissingPalette()
        }
        instance.observe { [weak self] request in
            guard let self else { return }
            if let arguments = request.export {
                self.startExport(arguments) { instance.finish(request, error: $0) }
            } else if request.urls.isEmpty {
                self.routedAtLaunch = true
                self.showHome()
            } else {
                self.application(NSApp, open: request.urls)
            }
        }
        if args.contains("--export") {
            startExport(args) { error in
                if let error { fputs(error + "\n", stderr) }
                if !self.routedAtLaunch { exit(error == nil ? 0 : 1) }
            }
        } else if !routedAtLaunch, notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool != false {
            showHome()
        }
    }

    @objc(openStudioTool:userData:error:)
    func openStudioTool(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        let caller = currentStudio()
        routedAtLaunch = true
        // A Studio session can still send the old service's userData after an upgrade.
        DispatchQueue.main.async { self.openHome(from: caller) }
    }

    private func startExport(_ arguments: [String], completion: @escaping (String?) -> Void) {
        let id = UUID()
        let module = PrintCheckWindow()
        exports[id] = module
        module.exportFinished = { [weak self, weak module] error in
            module?.exportFinished = nil
            module?.window?.close()
            self?.exports.removeValue(forKey: id)
            completion(error)
        }
        module.show(studio: nil, arguments: arguments)
    }

    private func currentStudio() -> pid_t? {
        if let app = NSWorkspace.shared.frontmostApplication, isStudio(app) {
            return app.processIdentifier
        }
        let ids = Set(studioProcesses())
        if let lastStudio, ids.contains(lastStudio) { return lastStudio }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return windows.first {
            ($0[kCGWindowLayer as String] as? Int) == 0 &&
                ($0[kCGWindowOwnerPID as String] as? Int32).map(ids.contains) == true
        }?[kCGWindowOwnerPID as String] as? Int32
    }

    @objc private func activated(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           isStudio(app) {
            lastStudio = app.processIdentifier
            editor.activeApp(notification)
        }
    }

    private func toolMenu() -> NSMenu {
        let menu = NSMenu(title: "PandaKit")
        for group in Tool.Group.allCases {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(.sectionHeader(title: group.title(english: english)))
            for tool in group.tools {
                let item = menu.addItem(withTitle: tool.title(english: english), action: #selector(choose(_:)), keyEquivalent: "")
                item.representedObject = tool.rawValue
                item.target = self
            }
        }
        return menu
    }

    private func refreshMenu() {
        let menu = toolMenu()
        menu.addItem(.separator())
        let toggle = menu.addItem(withTitle: english ? "Show floating tools in Studio" : "在 Studio 显示悬浮工具",
                                  action: #selector(toggleFloating), keyEquivalent: "")
        toggle.target = self
        toggle.state = floatingEnabled ? .on : .off
        floating.update(enabled: floatingEnabled, english: english)
        menu.addItem(withTitle: english ? "简体中文" : "English", action: #selector(switchLanguage), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: english ? "About PandaKit" : "关于 PandaKit", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: english ? "Quit PandaKit" : "退出 PandaKit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.insertItem(withTitle: english ? "PandaKit Workspace" : "PandaKit 工作台", action: #selector(showHome), keyEquivalent: "", at:0).target=self
        status.menu = menu
        installMainMenu()
    }

    private func installMainMenu() {
        let bar=NSMenu()
        func attach(_ menu:NSMenu) {
            let item=NSMenuItem()
            item.submenu=menu
            bar.addItem(item)
        }
        let product=toolMenu()
        product.insertItem(withTitle:english ? "About PandaKit" : "关于 PandaKit",action:#selector(showAbout),keyEquivalent:"",at:0).target=self
        product.insertItem(withTitle:english ? "PandaKit Workspace" : "PandaKit 工作台",action:#selector(showHome),keyEquivalent:"1",at:1).target=self
        product.insertItem(.separator(),at:2)
        product.addItem(.separator())
        if let updater = updates?.updater {
            let settings = NSMenu(title:english ? "Software Updates" : "软件更新")
            let check = settings.addItem(withTitle:english ? "Check automatically" : "自动检查更新",action:#selector(toggleUpdateChecks),keyEquivalent:"")
            check.state = updater.automaticallyChecksForUpdates ? .on : .off
            check.target = self
            let install = settings.addItem(withTitle:english ? "Automatically download and install" : "自动下载并安装",action:#selector(toggleUpdateDownloads),keyEquivalent:"")
            install.state = updater.automaticallyDownloadsUpdates && updater.automaticallyChecksForUpdates ? .on : .off
            install.target = self
            product.addItem(withTitle:settings.title,action:nil,keyEquivalent:"").submenu=settings
        }
        product.addItem(withTitle: english ? "简体中文" : "English", action: #selector(switchLanguage), keyEquivalent: "").target = self
        product.addItem(withTitle:english ? "Quit PandaKit" : "退出 PandaKit",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        attach(product)
        let file=NSMenu(title:english ? "File" : "文件")
        file.addItem(withTitle:english ? "Open Studio Project…" : "打开 Studio 项目…",action:#selector(openStudioFile),keyEquivalent:"o").target=self
        file.addItem(withTitle:english ? "Recolor a Saved Project…" : "打开已有项目配色…",action:#selector(openColorFile),keyEquivalent:"").target=self
        file.addItem(.separator())
        file.addItem(withTitle:english ? "Close Window" : "关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        attach(file)
        let edit=NSMenu(title:english ? "Edit" : "编辑")
        for (zh,en,action,key) in [("剪切","Cut","cut:","x"),("拷贝","Copy","copy:","c"),("粘贴","Paste","paste:","v"),("全选","Select All","selectAll:","a")] {
            edit.addItem(withTitle:english ? en : zh,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        attach(edit)
        let windows=NSMenu(title:english ? "Window" : "窗口")
        attach(windows)
        NSApp.windowsMenu=windows
        NSApp.mainMenu=bar
    }

    private func startUpdates() {
        guard BuildVariant.current == .standard, updates == nil else { return }
        do { updates = try PandaKitUpdates() }
        catch { NSAlert(error: error).runModal() }
    }
    @objc private func toggleUpdateChecks() {
        guard let updater=updates?.updater else { return }
        updater.automaticallyChecksForUpdates.toggle()
        refreshMenu()
    }
    @objc private func toggleUpdateDownloads() {
        guard let updater=updates?.updater else { return }
        let enable = !(updater.automaticallyDownloadsUpdates && updater.automaticallyChecksForUpdates)
        if enable { updater.automaticallyChecksForUpdates = true }
        updater.automaticallyDownloadsUpdates = enable
        refreshMenu()
    }
    @objc private func showHome() { home.show(english:english,preferred:currentStudio()) }
    private func openHome(from studio: pid_t?) {
        if let studio { home.bind(studio: studio, identity: nil) }
        home.show(english: english, preferred: studio)
    }
    @objc private func openStudioFile() { showHome(); home.openFile() }
    private func withBlender(_ action: @escaping () -> Void) {
        if ModelEngine.current == .builtin || BlenderRuntime.installed() != nil { action() }
        else { dependencies.show(english:english, then:action) }
    }
    @objc private func openColorFile() { withBlender { self.editor.show(.projectPanel,studio:nil) } }

    private func refreshLanguage() {
        if status != nil { refreshMenu() }
        home.updateLanguage(english)
        home.refresh(preferred:currentStudio())
        editor.refreshLanguage()
        printCheck?.refreshLanguage()
        updateAboutLanguage()
    }

    private func updateAboutLanguage() {
        about?.title = english ? "About PandaKit" : "关于 PandaKit"
        pandaQuote.stringValue = english ? "Panda: “Ever since I was little, I’ve wanted to have my photo taken in color.”" : "“我从小的梦想就是拍张彩色照片”"
        pandaStory.stringValue = english ? "That’s the panda in PandaKit. It helps you choose colors for your models and match them to the filament you’ll print with." : "PandaKit 的名字就来自这只想拍彩照的熊猫。它帮你给模型选颜色，再把颜色配到实际打印的耗材上。"
    }

    @objc private func showAbout() {
        if about == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 438, height: 308),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let info = Bundle.main.infoDictionary ?? [:]
            let version = info["CFBundleShortVersionString"] as? String ?? ""
            let build = info["CFBundleVersion"] as? String ?? ""
            let icon = NSImageView(image: NSApp.applicationIconImage)
            let name = NSTextField(labelWithString: "PandaKit")
            name.font = .systemFont(ofSize: 20, weight: .semibold)
            let detail = NSTextField(labelWithString: "\(version) (\(build))")
            detail.textColor = .secondaryLabelColor
            let repository = NSButton(title: "GitHub · zouxiao7777/PandaKit", target: self, action: #selector(openRepository))
            let author = NSButton(title: "GitHub · @zouxiao7777", target: self, action: #selector(openAuthor))
            for link in [repository, author] { link.isBordered = false; link.contentTintColor = .linkColor }
            pandaQuote.font = .systemFont(ofSize: 16, weight: .semibold)
            pandaStory.textColor = .secondaryLabelColor
            for field in [pandaQuote, pandaStory] {
                field.alignment = .center
                field.preferredMaxLayoutWidth = 370
                field.widthAnchor.constraint(equalToConstant: 370).isActive = true
            }
            let stack = NSStackView(views: [icon, name, detail, pandaQuote, pandaStory, repository, author])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 6
            stack.setCustomSpacing(14, after: detail)
            stack.setCustomSpacing(12, after: pandaStory)
            stack.translatesAutoresizingMaskIntoConstraints = false
            let view = window.contentView!
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                icon.widthAnchor.constraint(equalToConstant: 64), icon.heightAnchor.constraint(equalToConstant: 64),
                stack.centerXAnchor.constraint(equalTo: view.centerXAnchor), stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
            ])
            window.center()
            about = window
        }
        updateAboutLanguage()
        about?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc private func openRepository() { NSWorkspace.shared.open(URL(string: "https://github.com/zouxiao7777/PandaKit")!) }
    @objc private func openAuthor() { NSWorkspace.shared.open(URL(string: "https://github.com/zouxiao7777")!) }

    @objc private func toggleFloating() {
        UserDefaults.standard.set(!floatingEnabled, forKey: "floatingTools")
        refreshMenu()
    }

    @objc private func switchLanguage() {
        setInterfaceLanguage(english ? .chinese : .english)
    }

    private func setInterfaceLanguage(_ language: InterfaceLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: InterfaceLanguage.preference)
        refreshLanguage()
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let tool = Tool(rawValue: id) else { return }
        if let pid = StudioWindow.front()?.pid {
            open(tool, studio:pid, object:nil)
        } else {
            if home.window == nil { showHome() }
            home.withProject { self.open(tool,studio:$0?.pid,object:nil,identity:$0?.identity) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showHome()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { openURL(url) }
    }
    private func openURL(_ url: URL) {
        routedAtLaunch=true
        if url.isFileURL {
            if url.pathExtension.lowercased() == "3mf" {
                showHome();home.openProject(url)
            } else if modelExtensions.contains(url.pathExtension.lowercased()) {
                let studio = currentStudio()
                withBlender { self.editor.show(.source(url),studio:studio) }
            }
            return
        }
        guard let command=url.host else { return }
        let legacyCheck=url.scheme=="pandakit-check" && command=="project"
        guard legacyCheck || url.scheme=="pandakit" || url.scheme=="pandakit-color" else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let rawPID = query.first { $0.name == "pid" }?.value
        let pid: pid_t?
        if let rawPID {
            guard let id = Int32(rawPID), isStudio(NSRunningApplication(processIdentifier: id)) else { return }
            pid = id
        } else { pid = currentStudio() }
        if url.scheme == "pandakit", command == "home" {
            openHome(from: pid)
            return
        }
        guard let tool = legacyCheck ? Tool.check : Tool(rawValue: command) else { return }
        var target:EditTarget?
        if tool == .edit, let payload=query.first(where:{$0.name=="selection"})?.value {
            guard let data=Data(base64Encoded:payload),let value=try? JSONDecoder().decode(EditTarget.self,from:data),value.pid==pid else { return }
            target=value
        }
        open(tool, studio: pid, object: query.first { $0.name == "name" }?.value, target:target)
    }

    private func open(_ tool: Tool, studio: pid_t?, object: String?, target: EditTarget? = nil, identity: String? = nil) {
        if let studio { home.bind(studio: studio, identity: identity ?? target?.projectIdentity) }
        if tool == .autosave {
            autoSave.show(studio: studio, identity: identity, english: english)
            return
        }
        if tool == .check {
            showPrintCheck(studio: studio)
            return
        }
        guard ModelEngine.current == .builtin || BlenderRuntime.installed() != nil else {
            dependencies.show(english:english) { self.open(tool,studio:studio,object:object,target:target,identity:identity) }
            return
        }
        if tool == .importModel {
            editor.show(.importHome(studio, identity),studio:studio)
            return
        }
        var entry=target
        if entry == nil, let studio {
            let matches=StudioProject.running(lastActive:studio,all:true).filter { $0.pid==studio }
            let name=object.flatMap { Data(base64Encoded:$0) }.flatMap { String(data:$0,encoding:.utf8) }
            let projectID = identity ?? (matches.count == 1 ? matches[0].identity : nil)
            entry = name.map { EditTarget(pid: studio, projectIdentity: projectID, names: [$0]) }
                ?? EditTarget.capture(pid: studio, projectIdentity: projectID)
        }
        editor.show(.edit(entry),studio:studio)
    }
    private func showPrintCheck(studio: pid_t?, arguments: [String] = []) {
        if printCheck == nil {
            let module = PrintCheckWindow()
            module.onClose = { [weak self] in self?.printCheck = nil }
            printCheck = module
        }
        printCheck?.show(studio: studio, arguments: arguments)
    }

    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        (printCheck?.allowDiscard() ?? true) && editor.canLeave() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        printCheck?.shutdown()
        editor.cleanUpOnQuit()
    }

}

let instance: SingleInstance
do { instance = try SingleInstance() } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
let app = NSApplication.shared
if instance.primary {
    MainActor.assumeIsolated {
        let launcher = Launcher()
        app.setActivationPolicy(.regular)
        app.delegate = launcher
        withExtendedLifetime(launcher) { app.run() }
    }
} else if CommandLine.arguments.contains("--export") {
    let request = SingleInstance.Request(export: Array(CommandLine.arguments.dropFirst()))
    do { try instance.forward(request); try instance.waitForExport(request) }
    catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
} else {
    let forwarder = ForwardLaunch(instance)
    app.setActivationPolicy(.prohibited)
    app.delegate = forwarder
    withExtendedLifetime(forwarder) { app.run() }
}
