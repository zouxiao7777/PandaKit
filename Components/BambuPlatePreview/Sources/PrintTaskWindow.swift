import AppKit
import ApplicationServices

/// The send dialog can be a standalone wx window or a sheet. When macOS
/// omits its capture title, match its accessibility frame within the same PID.
struct PrintTaskWindow {
    let frame: CGRect
    let grams: Double?
    let thumbnail: CGRect?

    static func isTaskTitle(_ title: String) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["发送打印任务", "發送列印任務", "發送打印任務", "send print job", "send print task"].contains(name)
    }

    func matches(_ other: CGRect) -> Bool {
        abs(frame.minX-other.minX) <= 2 && abs(frame.minY-other.minY) <= 2 &&
        abs(frame.width-other.width) <= 2 && abs(frame.height-other.height) <= 2
    }

    static func visible(in pid: pid_t) -> PrintTaskWindow? {
        guard AXIsProcessTrusted() else { return nil }
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let roots = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let sheets = roots.flatMap { (attribute($0, kAXChildrenAttribute) as? [AXUIElement] ?? []).filter { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole } }
        let tasks = (roots + sheets).filter { isTaskTitle(attribute($0, kAXTitleAttribute) as? String ?? "") }
        guard let window = tasks.first, tasks.allSatisfy({ CFEqual($0, window) }),
              let position = attribute(window, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        let labels = (attribute(window, kAXChildrenAttribute) as? [AXUIElement] ?? []).compactMap {
            attribute($0, kAXValueAttribute) as? String
        }
        let weights = labels.compactMap { label -> Double? in
            let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.hasSuffix(" g") else { return nil }
            return Double(text.dropLast(2).replacingOccurrences(of: ",", with: "."))
        }
        let thumbnail = (attribute(window, kAXChildrenAttribute) as? [AXUIElement] ?? []).first.flatMap { element -> CGRect? in
            guard attribute(element, kAXRoleAttribute) as? String == kAXImageRole,
                  let rect = AXPrint.frame(element), rect.width >= 70, rect.height >= 70 else { return nil }
            return rect
        }
        return PrintTaskWindow(frame: CGRect(origin: point, size: dimensions), grams: weights.count == 1 ? weights[0] : nil, thumbnail: thumbnail)
    }
}
