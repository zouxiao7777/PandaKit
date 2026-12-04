import AppKit

@MainActor
final class BlenderDependencies: NSObject, NSWindowDelegate {
    private let window = PandaKitWindow(size:NSSize(width:480, height:195), minimum:NSSize(width:450, height:190))
    private let message = NSTextField(wrappingLabelWithString:"")
    private let installButton = NSButton()
    private let closeButton = NSButton()
    private let progress = NSProgressIndicator()
    private let locate: () -> BlenderRuntime?
    private let install: () throws -> Void
    private var english = false
    private var installing = false
    private var resume: (() -> Void)?
    var statusChanged: (() -> Void)?

    init(locate: @escaping () -> BlenderRuntime? = BlenderRuntime.installed,
         install: @escaping () throws -> Void = {
             try BlenderInstallation.ensureInstalled(in: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
         }) {
        self.locate = locate
        self.install = install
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
        let content = NSStackView(views:[message,progress,row])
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
        window.title = t("依赖检查","Dependency check")
        installButton.title = t("下载并安装 Blender","Download and install Blender")
        closeButton.title = t("关闭","Close")
        if !installing { refresh() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @discardableResult private func refresh() -> Bool {
        let runtime = locate()
        installButton.isHidden = runtime != nil
        if let runtime {
            message.stringValue = t("已安装 Blender ","Blender installed · ") + runtime.version + "\n" + runtime.executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
        } else {
            message.stringValue = t("模型配色需要 Blender 4.5 或更高版本及其内置 Python。可从 Blender 官方下载约 319 MB 的安装包，安装到当前用户的「应用程序」文件夹。","Model coloring requires Blender 4.5 or later with its bundled Python. Download the official 319 MB package and install it in your Applications folder.")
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
        let work = install
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                self.installing = false
                self.progress.stopAnimation(nil)
                self.installButton.isEnabled = true
                if self.refresh() {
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
    func windowWillClose(_ notification:Notification) { resume = nil }
}
