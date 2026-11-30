import AppKit

func pandaKitMark(side: CGFloat) -> NSImage? {
    guard let mark = Bundle.main.image(forResource: "PandaKitMark")?.copy() as? NSImage else { return nil }
    mark.size = NSSize(width: side, height: side)
    mark.isTemplate = false
    return mark
}

enum Tool: String, CaseIterable {
    case autosave, check, importModel = "import", edit

    enum Group: CaseIterable {
        case utilities, colors
        var tools: [Tool] { self == .utilities ? [.autosave, .check] : [.importModel, .edit] }
        func title(english: Bool) -> String {
            self == .utilities ? (english ? "Utilities" : "实用工具") : (english ? "Color Management" : "配色管理")
        }
    }
    var symbol: String {
        switch self {
        case .autosave: return "clock.arrow.circlepath"
        case .check: return "magnifyingglass"
        case .importModel: return "square.and.arrow.down"
        case .edit: return "paintpalette"
        }
    }

    func title(english: Bool) -> String {
        switch self {
        case .autosave: return english ? "AutoSave…" : "自动保存…"
        case .importModel: return english ? "Import and Match Colors…" : "导入并配色…"
        case .edit: return english ? "Recolor Selected Object…" : "调整所选对象配色…"
        case .check: return english ? "Print Color Check" : "打印配色核对"
        }
    }
}

final class Launcher: NSObject, NSApplicationDelegate {
    private var exports = [UUID: PrintCheckWindow]()
    private var printCheck: PrintCheckWindow?
    private let home = ProjectHome()
    private let editor = ColorEditorWindow()
    private var routedAtLaunch = false
    private var servicePID: pid_t?
    private let autoSave = AutoSave()
    private var about: PandaKitWindow?
    private var status: NSStatusItem!
    private var lastStudio: pid_t?
    private var floatingEnabled: Bool { UserDefaults.standard.object(forKey: "floatingTools") as? Bool ?? true }
    private var toolbarRequest = UUID()
    private lazy var floating = FloatingTools { [unowned self] tool, window in
        self.openFromToolbar(tool, window: window)
    }
    private var english: Bool {
        let language = UserDefaults.standard.string(forKey: "menuLanguage")
        return language.map { $0 == "en" } ?? !(Locale.preferredLanguages.first?.hasPrefix("zh") ?? true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = Array(CommandLine.arguments.dropFirst())
        lastStudio = currentStudio()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "PandaKit"
        status.button?.image = pandaKitMark(side: 18)
        status.button?.imagePosition = .imageLeading
        status.button?.setAccessibilityLabel("PandaKit")
        status.autosaveName = "PandaKit"
        refreshMenu()
        home.invoke = { [weak self] tool, project in self?.open(tool, studio: project?.pid, object: nil, identity: project?.identity) }
        editor.languageChanged = { [weak self] in self?.refreshLanguage() }
        SessionPresets.observe { [weak self] in
            guard let editor=self?.editor,editor.ready,editor.importing,!editor.saving else { return }
            editor.colors.retryMissingPalette()
        }
        autoSave.start()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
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
        } else if !routedAtLaunch { showHome() }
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
            if group != .utilities { menu.addItem(.separator()) }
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
        product.addItem(withTitle: english ? "简体中文" : "English", action: #selector(switchLanguage), keyEquivalent: "").target = self
        product.addItem(withTitle:english ? "Quit PandaKit" : "退出 PandaKit",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        attach(product)
        let file=NSMenu(title:english ? "File" : "文件")
        file.addItem(withTitle:english ? "Open Studio Project…" : "打开 Studio 工程…",action:#selector(openStudioFile),keyEquivalent:"o").target=self
        file.addItem(withTitle:english ? "Recolor a Saved Project…" : "打开已有工程配色…",action:#selector(openColorFile),keyEquivalent:"").target=self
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

    @objc private func showHome() { home.show(english:english,preferred:currentStudio()) }
    @objc private func openStudioFile() { showHome(); home.openFile() }
    @objc private func openColorFile() { editor.show(.projectPanel,studio:nil) }

    private func refreshLanguage() {
        if status != nil { refreshMenu() }
        home.updateLanguage(english)
        home.refresh(preferred:currentStudio())
        editor.refreshLanguage()
        printCheck?.refreshLanguage()
    }

    @objc private func showAbout() {
        if about == nil {
            let window = PandaKitWindow(size: NSSize(width: 320, height: 205), minimum: NSSize(width: 240, height: 170))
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
            let stack = NSStackView(views: [icon, name, detail, repository, author])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 8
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
        about?.title = english ? "About PandaKit" : "关于 PandaKit"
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
        UserDefaults.standard.set(english ? "zh" : "en", forKey: "menuLanguage")
        refreshLanguage()
    }

    private func openFromToolbar(_ tool: Tool, window: StudioWindow) {
        let request = UUID()
        toolbarRequest = request
        guard tool == .edit else { open(tool, studio: window.pid, object: nil); return }
        let projects = StudioProject.running(lastActive: window.pid, all: true).filter { $0.pid == window.pid }
        let identity = projects.count == 1 ? projects[0].identity : nil
        Task { @MainActor in
            let rows = selectedObjectRows(window.pid)
            var names = Set(rows.flatMap { $0 })
            if rows.isEmpty {
                names = await CanvasSelection.read(pid: window.pid, windowID: window.id)
            }
            guard request == self.toolbarRequest else { return }
            let target = EditTarget(pid: window.pid, projectIdentity: identity, names: names,
                                    needsScreenPermission: names.isEmpty && !CGPreflightScreenCaptureAccess(), selectedRows: rows)
            self.open(tool, studio: window.pid, object: nil, target: target)
        }
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let tool = Tool(rawValue: id) else { return }
        if let pid = servicePID ?? StudioWindow.front()?.pid {
            open(tool, studio:pid, object:nil)
        } else {
            if home.window == nil { showHome() }
            home.withProject { open(tool,studio:$0?.pid,object:nil,identity:$0?.identity) }
        }
    }

    @objc(showPandaKit:userData:error:)
    func showPandaKit(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        lastStudio = currentStudio()
        let caller = lastStudio
        DispatchQueue.main.async {
            self.servicePID=caller
            self.showMenu()
            self.servicePID=nil
        }
    }

    private func showMenu() {
        if let button = status?.button, button.window?.isVisible == true {
            button.performClick(nil)
        } else if let menu = status?.menu {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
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
                editor.show(.source(url),studio:currentStudio())
            }
            return
        }
        guard let command=url.host else { return }
        let legacyCheck=url.scheme=="pandakit-check" && command=="project"
        guard legacyCheck || url.scheme=="pandakit" || url.scheme=="pandakit-color",
              let tool=legacyCheck ? Tool.check : Tool(rawValue:command) else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let rawPID = query.first { $0.name == "pid" }?.value
        let pid: pid_t?
        if let rawPID {
            guard let id = Int32(rawPID), isStudio(NSRunningApplication(processIdentifier: id)) else { return }
            pid = id
        } else { pid = currentStudio() }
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
            autoSave.show(studio: studio, english: english)
            return
        }
        if tool == .check {
            showPrintCheck(studio: studio)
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
            entry=EditTarget(pid:studio,projectIdentity:identity ?? (matches.count==1 ? matches[0].identity : nil),
                             names:name.map { [$0] } ?? [],selectedRows:name==nil ? selectedObjectRows(studio) : nil)
        }
        editor.show(.edit(entry),studio:studio)
    }
    private func showPrintCheck(studio: pid_t?, arguments: [String] = []) {
        if printCheck == nil {
            let module = PrintCheckWindow()
            module.languageChanged = { [weak self] in self?.refreshLanguage() }
            module.onClose = { [weak self] in self?.printCheck = nil }
            printCheck = module
        }
        printCheck?.show(studio: studio, arguments: arguments)
    }

    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        editor.canLeave() ? .terminateNow : .terminateCancel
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
    let launcher = Launcher()
    app.setActivationPolicy(.regular)
    app.delegate = launcher
    withExtendedLifetime(launcher) { app.run() }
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
