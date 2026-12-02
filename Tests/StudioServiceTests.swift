import AppKit

@main struct StudioServiceTests {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let info = try Data(contentsOf: root.appendingPathComponent("Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as! [String: Any]
        let services = plist["NSServices"] as! [[String: Any]]
        precondition(plist["CFBundleDevelopmentRegion"] as? String == "en")
        precondition(services.compactMap { $0["NSUserData"] as? String } == ["general", "colors", "utilities"])

        let cases: [(String, String, [String], [String], [StudioServiceCommand])] = [
            ("PandaKit-General", "PandaKit-通用", ["Home"], ["首页"], [.home]),
            ("PandaKit-Color Management", "PandaKit-颜色管理", ["Import and Match Colors", "Recolor Selected Object"],
             ["导入并配色", "调整选择对象配色"], [.tool(.importModel), .tool(.edit)]),
            ("PandaKit-Utilities", "PandaKit-实用工具", ["Print Check", "AutoSave"], ["打印核对", "自动保存"],
             [.tool(.check), .tool(.autosave)])
        ]
        for english in [true, false] {
            let language = english ? "en" : "zh-Hans"
            let data = try Data(contentsOf: root.appendingPathComponent("Assets/\(language).lproj/ServicesMenu.strings"))
            let titles = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
            for (service, expected) in zip(services, cases) {
                let (en, zh, enItems, zhItems, commands) = expected
                let key = (service["NSMenuItem"] as! [String: String])["default"]!
                precondition(key == en && titles[key] == (english ? en : zh))
                precondition(service["NSMessage"] as? String == "openStudioServiceGroup")
                let context = service["NSRequiredContext"] as! [String: [String]]
                precondition(context["NSApplicationIdentifier"] == ["com.bambulab.bambu-studio", "local.pandakit.studio"])
                let group = StudioServiceGroup(rawValue: service["NSUserData"] as! String)!
                let picker = StudioServiceMenu(group: group, english: english)
                precondition(picker.selection == nil)
                precondition(picker.menu.items.map(\.title) == (english ? enItems : zhItems))
                for (index, command) in commands.enumerated() {
                    picker.menu.performActionForItem(at: index)
                    precondition(picker.selection == command)
                }
            }
        }
        print("PASS three Studio services, localized group and command names, five native menu actions")
    }
}
