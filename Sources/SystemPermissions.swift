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
    private var requestedRecording = false
    private var effectiveRecording: Bool?
    var statusChanged: (() -> Void)?
    private var lastScreenPreflight = false
    private var english = false

    private func t(_ zh: String,_ en: String) -> String { english ? en : zh }

    private var accessibilityName: String { t("辅助功能","Accessibility") }
    private var recordingName: String { t("录屏","Screen Recording") }
    private var recordingChecking: String { recordingName + " · " + t("检测中…","Checking…") }
    private var recordingFailed: String { recordingName + " · " + t("检测失败","Check failed") }
    private func status(_ name: String, allowed: Bool) -> String {
        name + " · " + (allowed ? t("已授权","Allowed") : t("未授权","Needs access"))
    }

    func recordScreenAccess(_ allowed:Bool) {
        lastScreenPreflight=CGPreflightScreenCaptureAccess()
        effectiveRecording=allowed
        statusChanged?()
    }
    private func recordingAccess() -> Bool {
        let preflight=CGPreflightScreenCaptureAccess()
        if preflight != lastScreenPreflight { effectiveRecording=nil;lastScreenPreflight=preflight }
        return effectiveRecording ?? preflight
    }
    func currentAccess() -> (accessibility:Bool, recording:Bool) {
        (AXIsProcessTrusted(), recordingAccess())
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
        sheet=alert;requestedRecording=false
        refresh()
        alert.beginSheetModal(for:parent) { [weak self] _ in
            guard let self else{return}
            self.timer?.invalidate();self.timer=nil
            self.recordingCheck?.cancel();self.recordingCheck=nil
            self.sheet=nil
        }
        timer=Timer.scheduledTimer(withTimeInterval:1,repeats:true){ [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        if currentAccess().recording { requestRecording(openIfDenied:false) }
    }

    private func updateStatus(_ label:NSTextField, name:String, allowed:Bool) {
        label.stringValue = status(name,allowed:allowed)
        label.textColor = allowed ? .labelColor : .systemRed
    }
    private func refresh() {
        let previous=lastScreenPreflight, access=currentAccess()
        updateStatus(accessibility,name:accessibilityName,allowed:access.accessibility)
        if recordingCheck == nil {
            updateStatus(recording,name:recordingName,allowed:access.recording)
            if !previous && lastScreenPreflight { requestRecording(openIfDenied:false) }
        }
        statusChanged?()
    }
    @objc private func refreshAccessibility() {
        updateStatus(accessibility,name:accessibilityName,allowed:AXIsProcessTrusted())
        statusChanged?()
    }
    @objc private func refreshRecording() {
        recordingCheck?.cancel()
        recordingCheck=nil
        effectiveRecording=nil
        let allowed = recordingAccess()
        updateStatus(recording,name:recordingName,allowed:allowed)
        if allowed { requestRecording(openIfDenied:false) }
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
        if requestedRecording {openPane("ScreenCapture")} else {requestRecording()}
    }
    private func requestRecording(openIfDenied:Bool=true) {
        guard recordingCheck == nil else {return}
        requestedRecording=true
        recording.stringValue=recordingChecking
        recording.textColor = .secondaryLabelColor
        recordingCheck=Task { @MainActor [weak self] in
            do {
                _ = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                guard !Task.isCancelled, let self else {return}
                self.recordScreenAccess(true)
                self.recordingCheck=nil
                self.updateStatus(self.recording,name:self.recordingName,allowed:true)
            } catch {
                guard !Task.isCancelled, let self else {return}
                self.recordingCheck=nil
                let e=error as NSError
                if e.domain==SCStreamErrorDomain && e.code==SCStreamError.Code.userDeclined.rawValue {
                    self.recordScreenAccess(false)
                    self.updateStatus(self.recording,name:self.recordingName,allowed:false)
                    if openIfDenied { self.openPane("ScreenCapture") }
                } else {
                    self.recording.stringValue=self.recordingFailed
                    self.requestedRecording=false
                }
            }
        }
    }
}
