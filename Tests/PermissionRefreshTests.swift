import AppKit
import ScreenCaptureKit

// PermissionGuide normally gets the launcher artwork from the application bundle.
func pandaKitMark(side: CGFloat) -> NSImage? { nil }

@main struct PermissionRefreshTests {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let parent = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 720, height: 560),
                              styleMask: [.titled], backing: .buffered, defer: false)
        var preflight = false
        var result: Result<Void, Error> = .success(())
        var checks = 0
        let permissions = SystemPermissions(screenPreflight: { preflight }, checkShareableContent: {
            checks += 1
            try result.get()
        })
        var notifications = 0
        permissions.statusChanged = { notifications += 1 }

        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        func pump(_ interval: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(interval)) }
        for english in [false, true] {
            preflight = false
            result = .success(())
            let beforeOpen = checks
            func t(_ zh: String, _ en: String) -> String { english ? en : zh }
            func status(_ name: String, _ allowed: Bool) -> String {
                name + " · " + (allowed ? t("已授权","Allowed") : t("未授权","Needs access"))
            }
            parent.orderFront(nil)
            permissions.show(for: parent, english: english)
            pump(0.3)
            guard let sheet = parent.attachedSheet, let content = sheet.contentView else { fatalError("No permission sheet") }
            let views = descendants(content)
            let buttons = views.compactMap { $0 as? NSButton }
            let fields = views.compactMap { $0 as? NSTextField }
            let refresh = buttons.filter { $0.title == t("刷新","Refresh") }
            precondition(refresh.count == 2)
            let axName = t("辅助功能","Accessibility"), screenName = t("录屏","Screen Recording")
            let ax = fields.first { $0.stringValue.hasPrefix(axName + " · ") }!
            let screen = fields.first { $0.stringValue.hasPrefix(screenName + " · ") }!
            let axRefresh = refresh.first { $0.accessibilityLabel() == t("刷新辅助功能授权状态","Refresh Accessibility status") }!
            let screenRefresh = refresh.first { $0.accessibilityLabel() == t("刷新录屏授权状态","Refresh Screen Recording status") }!
            let axSettings = buttons.first { $0.title == t("辅助功能设置…","Accessibility settings…") }!
            let screenSettings = buttons.first { $0.title == t("录屏设置…","Screen Recording settings…") }!
            func settle() {
                let end = Date().addingTimeInterval(8)
                while screen.stringValue.contains(t("检测中","Checking")), Date() < end { pump(0.02) }
                precondition(!screen.stringValue.contains(t("检测中","Checking")), "Recording check did not finish")
            }
            settle()
            precondition(checks == beforeOpen + 1 && screen.stringValue == status(screenName,true),
                         "Opening must verify effective access even when preflight returns false")
            func rect(_ v: NSView) -> NSRect { v.convert(v.bounds, to: content) }
            func aligned(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a-b) <= 1 }
            for (field, button, settings) in [(ax, axRefresh, axSettings), (screen, screenRefresh, screenSettings)] {
                for view: NSView in [field,button,settings] {
                    let frame = rect(view)
                    precondition(!view.isHiddenOrHasHiddenAncestor && !frame.isEmpty && content.bounds.contains(frame),
                                 "Permission control clipped at \(frame) in \(content.bounds)")
                }
                precondition(button.isEnabled && settings.isEnabled && button.image != nil)
                precondition(aligned(rect(field).midY,rect(button).midY) && aligned(rect(settings).midY,rect(button).midY))
                precondition(rect(field).maxX < rect(button).minX && rect(button).maxX < rect(settings).minX)
            }
            precondition(aligned(rect(axRefresh).minX,rect(screenRefresh).minX) &&
                         aligned(rect(axRefresh).width,rect(screenRefresh).width) && rect(axRefresh).midY > rect(screenRefresh).midY)

            ax.stringValue = "—"
            let beforeAX = notifications
            _ = NSApp.sendAction(axRefresh.action!, to: axRefresh.target, from: axRefresh)
            precondition(notifications > beforeAX && parent.attachedSheet === sheet)
            precondition(ax.stringValue == status(axName,AXIsProcessTrusted()))
            precondition(permissions.currentAccess().recording == true && screen.stringValue == status(screenName,true))

            let beforeScreen = checks
            ax.stringValue = "—"
            _ = NSApp.sendAction(screenRefresh.action!, to: screenRefresh.target, from: screenRefresh)
            settle()
            precondition(checks == beforeScreen + 1 && screen.stringValue == status(screenName,true))
            precondition(permissions.currentAccess().recording == true && ax.stringValue == "—" && parent.attachedSheet === sheet)

            result = .failure(NSError(domain:SCStreamErrorDomain, code:SCStreamError.Code.userDeclined.rawValue))
            _ = NSApp.sendAction(screenRefresh.action!, to: screenRefresh.target, from: screenRefresh)
            settle()
            precondition(permissions.currentAccess().recording == false && screen.stringValue == status(screenName,false))
            result = .success(())
            NotificationCenter.default.post(name:NSApplication.didBecomeActiveNotification, object:NSApp)
            settle()
            precondition(permissions.currentAccess().recording == true && screen.stringValue == status(screenName,true),
                         "Returning from Settings must see grants without a preflight change")

            result = .failure(NSError(domain:NSURLErrorDomain, code:NSURLErrorTimedOut))
            _ = NSApp.sendAction(screenRefresh.action!, to: screenRefresh.target, from: screenRefresh)
            settle()
            pump(1.2)
            precondition(screen.stringValue == screenName + " · " + t("检测失败","Check failed"))
            result = .success(())
            preflight = true
            pump(1.2)
            settle()
            precondition(permissions.currentAccess().recording == true && screen.stringValue == status(screenName,true))
            buttons.first { $0.title == t("完成","Done") }!.performClick(nil)
            pump(0.3)
            precondition(parent.attachedSheet == nil)
            print("PASS", english ? "English" : "中文", "permission controls, alignment, independent refresh")
        }
    }
}
