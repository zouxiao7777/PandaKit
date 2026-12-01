import AppKit
import ScreenCaptureKit

/// Run the two system requests in order so their settings panes do not replace each other.
@MainActor
final class SystemPermissions: NSObject {
    private let accessibility = NSTextField(labelWithString: "")
    private let recording = NSTextField(labelWithString: "")
    private let settings = NSWorkspace.shared
    private var sheet: NSAlert?
    private var timer: Timer?
    private var recordingCheck: Task<Void,Never>?
    private var requestedRecording = false
    private var wasTrusted = false
    private var lastScreenPreflight = false
    private var english = false

    private func t(_ zh: String,_ en: String) -> String { english ? en : zh }

    func show(for parent: NSWindow, english: Bool) {
        guard sheet == nil else {return}
        self.english=english
        let alert=NSAlert()
        alert.messageText=t("添加系统授权","App permissions")
        alert.informativeText=t("请在系统提示中允许 PandaKit。如果系统要求重新打开应用，请按提示操作。",
                                "Allow PandaKit when macOS asks. If prompted to reopen the app, follow the system prompt.")
        alert.addButton(withTitle:t("完成","Done"))
        let axButton=NSButton(title:t("辅助功能设置…","Accessibility settings…"),target:self,action:#selector(openAccessibility))
        let screenButton=NSButton(title:t("录屏设置…","Screen Recording settings…"),target:self,action:#selector(openRecording))
        let grid=NSGridView(views:[[accessibility,axButton],[recording,screenButton]])
        grid.rowSpacing=8
        grid.columnSpacing=16
        grid.column(at:0).xPlacement = .leading
        grid.column(at:1).xPlacement = .trailing
        grid.frame.size=grid.fittingSize
        alert.accessoryView=grid
        sheet=alert
        requestedRecording=false
        lastScreenPreflight=CGPreflightScreenCaptureAccess()
        wasTrusted=AXIsProcessTrusted()
        updateAccessibility(wasTrusted)
        recording.stringValue=t("录屏 · 待检测","Screen Recording · Not checked")
        grid.frame.size=grid.fittingSize
        alert.beginSheetModal(for:parent) { [weak self] _ in
            guard let self else{return}
            self.timer?.invalidate();self.timer=nil
            self.recordingCheck?.cancel();self.recordingCheck=nil
            self.sheet=nil
        }
        timer=Timer.scheduledTimer(withTimeInterval:1,repeats:true){ [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        if wasTrusted { requestRecording() } else { openAccessibility() }
    }

    private func updateAccessibility(_ allowed: Bool) {
        accessibility.stringValue = allowed ? t("辅助功能 · 已授权","Accessibility · Allowed") : t("辅助功能 · 待授权","Accessibility · Needs access")
    }
    private func refresh() {
        let allowed=AXIsProcessTrusted()
        updateAccessibility(allowed)
        if allowed && !wasTrusted && !requestedRecording { requestRecording() }
        wasTrusted=allowed
        let preflight=CGPreflightScreenCaptureAccess()
        if requestedRecording && recordingCheck == nil && preflight && !lastScreenPreflight {
            requestRecording(openIfDenied:false)
        }
        lastScreenPreflight=preflight
    }
    private func openPane(_ name: String) {
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+name) {settings.open(url)}
    }
    @objc private func openAccessibility() {
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        updateAccessibility(AXIsProcessTrustedWithOptions(options))
        openPane("Accessibility")
    }
    @objc private func openRecording() {
        if requestedRecording {openPane("ScreenCapture")} else {requestRecording()}
    }
    private func requestRecording(openIfDenied:Bool=true) {
        guard recordingCheck == nil else {return}
        requestedRecording=true
        recording.stringValue=t("录屏 · 检测中…","Screen Recording · Checking…")
        recordingCheck=Task { @MainActor [weak self] in
            do {
                _ = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                guard !Task.isCancelled, let self else {return}
                self.recording.stringValue=self.t("录屏 · 已授权","Screen Recording · Allowed")
                self.recordingCheck=nil
            } catch {
                guard !Task.isCancelled, let self else {return}
                self.recordingCheck=nil
                let e=error as NSError
                if e.domain==SCStreamErrorDomain && e.code==SCStreamError.Code.userDeclined.rawValue {
                    self.recording.stringValue=self.t("录屏 · 待授权","Screen Recording · Needs access")
                    if openIfDenied { self.openPane("ScreenCapture") }
                } else {
                    self.recording.stringValue=self.t("录屏 · 检测失败","Screen Recording · Check failed")
                    self.requestedRecording=false
                }
            }
        }
    }
}
