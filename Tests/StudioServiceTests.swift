import AppKit

@main struct StudioServiceTests {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let info = try Data(contentsOf: root.appendingPathComponent("Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as! [String: Any]
        let services = plist["NSServices"] as! [[String: Any]]
        precondition(plist["CFBundleDevelopmentRegion"] as? String == "en")
        precondition(services.compactMap { $0["NSUserData"] as? String } == ["home","import","edit","check","autosave"])
        for language in ["en", "zh-Hans"] {
            let data = try Data(contentsOf: root.appendingPathComponent("Assets/\(language).lproj/ServicesMenu.strings"))
            let titles = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
            let expected = language == "en" ? ["Home","Import and Match Colors","Recolor Selected Object","Print Check","AutoSave"]
                : ["首页","导入并配色","调整选择对象配色","打印核对","自动保存"]
            for (service, command) in zip(services, expected) {
                let key = (service["NSMenuItem"] as! [String: String])["default"]!
                precondition(titles[key] == "Pandakit-" + command)
                precondition(service["NSMessage"] as? String == "openStudioTool")
                let context = service["NSRequiredContext"] as! [String: [String]]
                precondition(context["NSApplicationIdentifier"]?.contains("com.bambulab.bambu-studio") == true)
            }
        }
        print("PASS five direct, localized Studio services")
    }
}
