import AppKit
import ScreenCaptureKit

extension Notification.Name {
    static let pandaKitRecordingAccess = Notification.Name("PandaKitRecordingAccess")
}

@MainActor
final class SystemPermissions: NSObject {
    private let accessibility = NSTextField(labelWithString: "")
    private let recording = NSTextField(labelWithString: "")
    private let settings = NSWorkspace.shared
    private var sheet: NSAlert?
    private var timer: Timer?
    private var recordingCheck: Task<Void,Never>?
    private var verifiedRecording: (preflight: Bool, allowed: Bool)?
    private var sheetPreflight = false
    var statusChanged: (() -> Void)?
    private var english = false
    private let screenPreflight: () -> Bool
    private let checkShareableContent: () async throws -> Void

    init(screenPreflight: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         checkShareableContent: @escaping () async throws -> Void = {
             _ = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
         }) {
        self.screenPreflight = screenPreflight
        self.checkShareableContent = checkShareableContent
    }

    private func t(_ zh: String,_ en: String) -> String { english ? en : zh }

    private var accessibilityName: String { t("辅助功能","Accessibility") }
    private var recordingName: String { t("录屏","Screen Recording") }
    private var recordingChecking: String { recordingName + " · " + t("检测中…","Checking…") }
    private var recordingFailed: String { recordingName + " · " + t("检测失败","Check failed") }
    private func status(_ name: String, allowed: Bool) -> String {
        name + " · " + (allowed ? t("已授权","Allowed") : t("未授权","Needs access"))
    }

    func recordScreenAccess(_ allowed:Bool) {
        recordingCheck?.cancel()
        recordingCheck = nil
        sheetPreflight = screenPreflight()
        verifiedRecording = (sheetPreflight, allowed)
        if sheet != nil { updateStatus(recording,name:recordingName,allowed:allowed) }
        statusChanged?()
    }
    func currentAccess() -> (accessibility:Bool, recording:Bool?) {
        let preflight = screenPreflight()
        if verifiedRecording?.preflight != preflight { verifiedRecording = nil }
        // A negative preflight can persist after a grant. Only an actual denial is conclusive.
        return (AXIsProcessTrusted(), verifiedRecording?.allowed ?? (preflight ? true : nil))
    }

    func show(for parent: NSWindow, english: Bool) {
        guard sheet == nil else {return}
        self.english=english
        let alert=NSAlert()
        alert.messageText=t("添加系统授权","App permissions")
        alert.informativeText=t("在「系统设置 → 隐私与安全性」中为当前使用的 PandaKit 开启以下两项权限。",
                                "In System Settings → Privacy & Security, enable both permissions for the copy of PandaKit you use.")
        alert.addButton(withTitle:t("完成","Done"))
        let axButton=NSButton(title:t("辅助功能设置…","Accessibility settings…"),target:self,action:#selector(openAccessibility))
        let screenButton=NSButton(title:t("录屏设置…","Screen Recording settings…"),target:self,action:#selector(openRecording))
        func refreshButton(_ description: String, _ action: Selector) -> NSButton {
            let button = NSButton(title:t("刷新","Refresh"),target:self,action:action)
            button.image = NSImage(systemSymbolName:"arrow.clockwise",accessibilityDescription:nil)
            button.imagePosition = .imageLeading
            button.toolTip = description
            button.setAccessibilityLabel(description)
            return button
        }
        let axRefresh = refreshButton(t("刷新辅助功能授权状态","Refresh Accessibility status"), #selector(refreshAccessibility))
        let screenRefresh = refreshButton(t("刷新录屏授权状态","Refresh Screen Recording status"), #selector(refreshRecording))
        let grid=NSGridView(views:[[accessibility,axRefresh,axButton],[recording,screenRefresh,screenButton]])
        grid.rowAlignment = .none
        grid.yPlacement = .center
        grid.rowSpacing=8
        grid.columnSpacing=16
        // NSAlert fixes its accessory size before the first asynchronous permission result.
        let statuses = [true,false].flatMap { allowed in
            [status(accessibilityName,allowed:allowed), status(recordingName,allowed:allowed)]
        } + [recordingChecking, recordingFailed]
        grid.column(at:0).width = statuses.map { NSTextField(labelWithString:$0).fittingSize.width }.max() ?? 0
        grid.column(at:0).xPlacement = .leading
        grid.column(at:1).xPlacement = .center
        grid.column(at:2).xPlacement = .trailing
        let axTitle=t("辅助功能","Accessibility")
        let screenTitle=t("录屏与系统录音","Screen & System Audio Recording")
        let help=t("如果 PandaKit 已开启，应用仍显示未授权，权限列表可能保留了旧版本。在对应列表中选中 PandaKit，点「−」移除，再点「+」添加当前的 PandaKit 并开启。若系统提示，请重新打开应用。",
                   "If PandaKit is switched on but still needs access, the list may contain an older copy. Select PandaKit in the affected list and click −. Click + to add your current copy, switch it on, and reopen the app if prompted.")
        let diagrams=NSStackView(views:[
            PermissionGuide(title:axTitle,symbol:"accessibility",description:axTitle+" · "+help),
            PermissionGuide(title:screenTitle,symbol:"rectangle.inset.filled.on.rectangle",description:screenTitle+" · "+help)
        ])
        diagrams.spacing=8
        let note=NSTextField(wrappingLabelWithString:help)
        note.font = .systemFont(ofSize:12);note.preferredMaxLayoutWidth=432
        let stack=NSStackView(views:[grid,diagrams,note])
        stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=10
        note.widthAnchor.constraint(equalToConstant:432).isActive=true
        stack.frame.size=stack.fittingSize;alert.accessoryView=stack
        sheet=alert
        refreshAccessibility()
        refreshRecording()
        alert.beginSheetModal(for:parent) { [weak self] _ in
            guard let self else{return}
            self.timer?.invalidate();self.timer=nil
            self.recordingCheck?.cancel();self.recordingCheck=nil
            NotificationCenter.default.removeObserver(self,name:NSApplication.didBecomeActiveNotification,object:NSApp)
            self.sheet=nil
        }
        NotificationCenter.default.addObserver(self,selector:#selector(appBecameActive(_:)),name:NSApplication.didBecomeActiveNotification,object:NSApp)
        timer=Timer.scheduledTimer(withTimeInterval:1,repeats:true){ [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshAccessibility()
                if self.screenPreflight() != self.sheetPreflight { self.refreshRecording() }
            }
        }
    }

    private func updateStatus(_ label:NSTextField, name:String, allowed:Bool) {
        label.stringValue = status(name,allowed:allowed)
        label.textColor = allowed ? .labelColor : .systemRed
    }
    @objc private func refreshAccessibility() {
        updateStatus(accessibility,name:accessibilityName,allowed:AXIsProcessTrusted())
        statusChanged?()
    }
    private func openPane(_ name: String) {
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+name) {settings.open(url)}
    }
    @objc private func openAccessibility() {
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        updateStatus(accessibility,name:accessibilityName,allowed:AXIsProcessTrustedWithOptions(options))
        openPane("Accessibility")
    }
    @objc private func openRecording() {
        openPane("ScreenCapture")
    }
    @objc private func appBecameActive(_ note: Notification) { refreshRecording() }
    @objc private func refreshRecording() {
        guard sheet != nil, recordingCheck == nil else {return}
        sheetPreflight = screenPreflight()
        recording.stringValue=recordingChecking
        recording.textColor = .secondaryLabelColor
        recordingCheck=Task { @MainActor [weak self, checkShareableContent] in
            do {
                try await checkShareableContent()
                guard !Task.isCancelled, let self else {return}
                self.recordingCheck=nil
                self.recordScreenAccess(true)
            } catch {
                guard !Task.isCancelled, let self else {return}
                self.recordingCheck=nil
                let e=error as NSError
                if e.domain==SCStreamErrorDomain && e.code==SCStreamError.Code.userDeclined.rawValue {
                    self.recordScreenAccess(false)
                } else {
                    self.recording.stringValue=self.recordingFailed
                    self.verifiedRecording=nil
                    self.statusChanged?()
                }
            }
        }
    }
}
