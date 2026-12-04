import AppKit
import Carbon

final class Installer: NSObject, NSApplicationDelegate {
    let installation = Installation(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
    let window = PandaKitWindow(size: NSSize(width: 510, height: 330), minimum: NSSize(width: 400, height: 325))
    let status = NSTextField(wrappingLabelWithString: "")
    let install = NSButton()
    let remove = NSButton()
    let blender = NSButton(checkboxWithTitle:"", target:nil, action:nil)
    let existingBlender = NSTextField(labelWithString:"")
    let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? true
    func t(_ zh: String, _ en: String) -> String { chinese ? zh : en }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = t("PandaKit 安装器", "PandaKit Installer")
        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 15
        content.edgeInsets = NSEdgeInsets(top: 22, left: 26, bottom: 22, right: 26)
        let heading = NSTextField(labelWithString: "PandaKit " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
        heading.font = .systemFont(ofSize: 24, weight: .semibold)
        content.addArrangedSubview(heading)
        let help = NSTextField(wrappingLabelWithString: t("切回 Bambu Studio，选中模型，直接点 PandaKit 工具条上的「所选对象配色」。拖动左侧把手可移动工具条，点箭头可收起或展开。", "In Bambu Studio, select a model and click Recolor Object on the PandaKit toolbar. Drag its handle to move it or click the arrow to collapse and expand."))
        help.preferredMaxLayoutWidth = 427
        content.addArrangedSubview(help)
        let path = NSTextField(labelWithString: "~/Applications/PandaKit.app")
        path.textColor = .secondaryLabelColor
        content.addArrangedSubview(path)
        existingBlender.stringValue = t("已检测到 Blender，将使用现有安装。","Blender found. PandaKit will use the existing installation.")
        content.addArrangedSubview(existingBlender)
        blender.title = t("同时安装 Blender（模型配色需要，下载约 319 MB）", "Install Blender for model coloring (319 MB download)")
        blender.state = .on
        content.addArrangedSubview(blender)
        status.preferredMaxLayoutWidth = 427
        status.setAccessibilityLabel(t("安装状态", "Installation status"))
        content.addArrangedSubview(status)
        for button in [install, remove] {
            button.bezelStyle = .rounded
            button.target = self
        }
        install.action = #selector(doInstall)
        install.keyEquivalent = "\r"
        remove.title = t("卸载", "Uninstall")
        remove.action = #selector(doRemove)
        let buttons = NSStackView(views: [install, remove])
        buttons.spacing = 10
        content.addArrangedSubview(buttons)
        window.showForm(content)
        refresh()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh(_ message: String? = nil) {
        let hasBlender = BlenderRuntime.installed() != nil
        existingBlender.isHidden = !hasBlender
        blender.isHidden = hasBlender
        blender.isEnabled = !hasBlender
        let version = installation.installedVersion()
        status.stringValue = message ?? version.map { t("已安装 ", "Installed ") + $0 } ?? t("尚未安装", "Ready to install")
        install.title = version == nil ? t("安装 PandaKit", "Install PandaKit") : t("更新 / 重新安装", "Update / Reinstall")
        install.isEnabled = true
        remove.isEnabled = version != nil
    }

    @objc func doInstall() { perform(installing: true) }
    @objc func doRemove() { perform(installing: false) }
    private func perform(installing: Bool) {
        install.isEnabled = false
        remove.isEnabled = false
        let needsBlender = installing && !blender.isHidden && blender.state == .on && BlenderRuntime.installed() == nil
        blender.isEnabled = false
        status.stringValue = installing ? t("正在安装…", "Installing…") : t("正在卸载…", "Uninstalling…")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if installing {
                    guard let payload = Bundle.main.url(forResource: "PandaKit", withExtension: "zip") else { throw CocoaError(.fileNoSuchFile) }
                    try self.installation.install(payload: payload)
                    if needsBlender {
                        DispatchQueue.main.async {
                            self.status.stringValue = self.t("PandaKit 已安装，正在下载和安装 Blender…","PandaKit installed. Downloading and installing Blender…")
                        }
                        do { try BlenderInstallation.ensureInstalled(in:self.installation.directory) } catch {
                            DispatchQueue.main.async {
                                self.refresh(self.t("PandaKit 已安装。可重试安装 Blender，或先使用自动保存和打印配色核对。","PandaKit is installed. Retry Blender setup or use AutoSave and Print Color Check now.") + " " + error.localizedDescription)
                            }
                            return
                        }
                    }
                } else { try self.installation.uninstall() }
                DispatchQueue.main.async {
                    if installing {
                        LSRegisterURL(self.installation.destination as CFURL, true)
                        NSUpdateDynamicServices()
                        let launch = NSWorkspace.OpenConfiguration()
                        launch.activates = false
                        NSWorkspace.shared.openApplication(at: self.installation.destination, configuration: launch) { _, error in
                            DispatchQueue.main.async {
                                self.refresh(error?.localizedDescription ?? self.t("已安装并启动。切回 Studio 即可看到 PandaKit 悬浮工具条。", "Installed and running. Switch to Studio to see the floating PandaKit toolbar."))
                            }
                        }
                    } else {
                        NSUpdateDynamicServices()
                        self.refresh(self.t("PandaKit 已移到废纸篓。", "PandaKit was moved to the Trash."))
                    }
                }
            } catch { DispatchQueue.main.async {
                self.refresh(error.localizedDescription)
            } }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        install.isEnabled ? .terminateNow : .terminateCancel
    }
}
let app = NSApplication.shared
let installer = Installer()
app.setActivationPolicy(.regular)
app.delegate = installer
app.run()
