import AppKit

enum StudioServiceCommand: Equatable {
    case home, tool(Tool)

    func title(english: Bool) -> String {
        switch self {
        case .home: return english ? "Home" : "首页"
        case .tool(.importModel): return english ? "Import and Match Colors" : "导入并配色"
        case .tool(.edit): return english ? "Recolor Selected Object" : "调整选择对象配色"
        case .tool(.check): return english ? "Print Check" : "打印核对"
        case .tool(.autosave): return english ? "AutoSave" : "自动保存"
        }
    }
}

enum StudioServiceGroup: String, CaseIterable {
    case general, colors, utilities

    var commands: [StudioServiceCommand] {
        switch self {
        case .general: return [.home]
        case .colors: return [.tool(.importModel), .tool(.edit)]
        case .utilities: return [.tool(.check), .tool(.autosave)]
        }
    }
}

@MainActor final class StudioServiceMenu: NSObject {
    let menu = NSMenu()
    private let commands: [StudioServiceCommand]
    private(set) var selection: StudioServiceCommand?

    init(group: StudioServiceGroup, english: Bool) {
        commands = group.commands
        super.init()
        for (index, command) in commands.enumerated() {
            let item = menu.addItem(withTitle: command.title(english: english),
                                    action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
        }
    }

    func popUp(at point: NSPoint) -> StudioServiceCommand? {
        menu.popUp(positioning: nil, at: point, in: nil)
        return selection
    }

    @objc private func choose(_ item: NSMenuItem) {
        selection = commands[item.tag]
    }
}
