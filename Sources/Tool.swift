import Foundation

enum Tool: String, CaseIterable {
    case autosave, check, importModel = "import", edit

    enum Group: CaseIterable {
        case colors, utilities
        var tools: [Tool] { self == .utilities ? [.autosave, .check] : [.importModel, .edit] }
        func title(english: Bool) -> String {
            self == .utilities ? (english ? "Utilities" : "实用工具") : (english ? "Color Management" : "配色管理")
        }
    }
    func toolbarTitle(english: Bool, autoSaveMinutes: Double?) -> String {
        switch self {
        case .importModel: return english ? "Import and Match Colors" : "导入并配色"
        case .edit: return english ? "Recolor Object" : "调整对象配色"
        case .autosave:
            guard let minutes = autoSaveMinutes else { return english ? "AutoSave (off)" : "自动保存（已关闭）" }
            let interval = minutes.formatted(.number.precision(.fractionLength(0...6)))
            return english ? "AutoSave (every \(interval) min)" : "自动保存（每\(interval)分）"
        case .check: return english ? "Print Check" : "打印核对"
        }
    }

    func toolbarHelp(english: Bool) -> String {
        switch self {
        case .importModel: return english ? "Import a model and match its colors" : "导入模型并进行配色"
        case .edit: return english ? "Adjust the selected model object’s colors" : "调整当前选择模型对象的配色"
        case .autosave: return english ? "Set the AutoSave interval" : "设置自动保存间隔"
        case .check: return english ? "Compare project and AMS colors" : "核对项目与 AMS 配色"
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
