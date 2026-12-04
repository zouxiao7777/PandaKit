import AppKit

@MainActor
final class BlenderDependencies: NSObject, NSWindowDelegate {
    private let window = PandaKitWindow(size:NSSize(width:480, height:240), minimum:NSSize(width:450, height:190))
    private let message = NSTextField(wrappingLabelWithString:"")
    private let installButton = NSButton()
    private let picker = NSPopUpButton()
    private var cancellation: BlenderCancellation?
    private let closeButton = NSButton()
    private let progress = NSProgressIndicator()
    private let locate: () -> BlenderRuntime?
    private let install: (BlenderCancellation) throws -> Void
    private var english = false
    private var installing = false
    private var resume: (() -> Void)?
    var statusChanged: (() -> Void)?

    init(locate: @escaping () -> BlenderRuntime? = BlenderRuntime.installed,
         install: (() throws -> Void)? = nil) {
        self.locate = locate
        self.install = { token in
            if let install { try install() }
            else { try BlenderInstallation.ensureInstalled(in: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"), cancellation: token) }
        }
        super.init()
        window.delegate = self
        window.styleMask.remove(.resizable)
        progress.style = .bar
        progress.isIndeterminate = true
        progress.isDisplayedWhenStopped = false
        installButton.target = self
        installButton.action = #selector(download)
        closeButton.target = self
        closeButton.action = #selector(close)
        closeButton.keyEquivalent = "\u{1b}"
        let row = NSStackView(views:[installButton,closeButton])
        picker.target = self
        picker.action = #selector(selectEngine)
        let content = NSStackView(views:[picker,message,progress,row])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.edgeInsets = NSEdgeInsets(top:20,left:22,bottom:16,right:22)
        message.widthAnchor.constraint(equalToConstant:430).isActive = true
        progress.widthAnchor.constraint(equalTo:message.widthAnchor).isActive = true
        window.showForm(content)
        window.center()
    }

    private func t(_ zh:String, _ en:String) -> String { english ? en : zh }

    func show(english:Bool, then action:(() -> Void)? = nil) {
        self.english = english
        if let action { resume = action }
        picker.removeAllItems()
        picker.addItems(withTitles:[t("内置","Built-in"), "Blender"])
        picker.selectItem(at: ModelEngine.current == .builtin ? 0 : 1)
        window.title = t("3D渲染引擎","3D rendering engine")
        picker.setAccessibilityLabel(window.title)
        installButton.title = t("下载并安装 Blender","Download and install Blender")
        closeButton.title = t("关闭","Close")
        if !installing { refresh() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc private func selectEngine() {
        let choice: ModelEngine = picker.indexOfSelectedItem == 0 ? .builtin : .blender
        let available = refresh()
        if choice == .builtin || available {
            UserDefaults.standard.set(choice.rawValue, forKey: ModelEngine.key)
            statusChanged?()
            finishRequest()
        }
    }

    @discardableResult private func refresh() -> Bool {
        if picker.indexOfSelectedItem == 0 {
            installButton.isHidden = true
            message.stringValue = t("内置引擎已就绪，可离线使用。","Built-in engine ready for offline use.")
            return true
        }
        let runtime = locate()
        installButton.isHidden = runtime != nil
        if let runtime {
            message.stringValue = t("已安装 Blender ","Blender installed · ") + runtime.version + "\n" + runtime.executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
        } else {
            message.stringValue = t("Blender 引擎需要 Blender 4.5 或更高版本及其内置 Python。可从 Blender 官方下载约 319 MB 的安装包，安装到当前用户的「应用程序」文件夹。","The optional Blender engine requires Blender 4.5 or later with its bundled Python. Download the official 319 MB package and install it in your Applications folder.")
        }
        statusChanged?()
        return runtime != nil
    }

    @objc private func download() {
        guard !installing else { return }
        if refresh() { finishRequest(); return }
        installing = true
        installButton.isEnabled = false
        progress.startAnimation(nil)
        message.stringValue = t("正在下载、校验并安装 Blender…","Downloading, verifying and installing Blender…")
        let token = BlenderCancellation()
        cancellation = token
        picker.isEnabled = false
        closeButton.title = t("取消安装","Cancel installation")
        let work = install
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try work(token) }
            DispatchQueue.main.async {
                self.installing = false
                self.cancellation = nil
                self.picker.isEnabled = true
                self.closeButton.title = self.t("关闭","Close")
                self.progress.stopAnimation(nil)
                self.installButton.isEnabled = true
                if self.refresh() {
                    if self.window.isVisible && self.picker.indexOfSelectedItem == 1 {
                        UserDefaults.standard.set(ModelEngine.blender.rawValue, forKey: ModelEngine.key)
                        self.statusChanged?()
                    }
                    self.finishRequest()
                } else {
                    let fallback = self.t("安装后未检测到可用的 Blender。","A usable Blender installation wasn't found.")
                    let detail: String
                    switch result {
                    case .success: detail = fallback
                    case .failure(let error): detail = error.localizedDescription
                    }
                    self.message.stringValue = detail
                    self.installButton.title = self.t("重试安装 Blender","Retry Blender installation")
                }
            }
        }
    }

    private func finishRequest() {
        guard let action = resume else { return }
        resume = nil
        window.close()
        action()
    }

    @objc private func close() { window.close() }
    func windowWillClose(_ notification:Notification) { cancellation?.cancel(); resume = nil }
}
