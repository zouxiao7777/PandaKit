import Foundation

@main struct StudioServiceTests {
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let contents = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
        let resources = contents?.appendingPathComponent("Resources") ?? root.appendingPathComponent("Assets")
        let info = try Data(contentsOf: (contents ?? root).appendingPathComponent("Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as! [String: Any]
        if plist["PandaKitPreview"] as? Bool == true {
            precondition(plist["NSServices"] == nil && plist["CFBundleURLTypes"] == nil && plist["CFBundleDocumentTypes"] == nil)
            precondition(plist["SUFeedURL"] == nil && plist["CFBundleIdentifier"] as? String == "local.pandakit.launcher.preview")
            print("PASS side-by-side preview leaves Studio routes and update feed to stable")
            return
        }
        let services = plist["NSServices"] as! [[String: Any]]
        precondition(plist["CFBundleDevelopmentRegion"] as? String == "en")
        precondition(services.count == 1)
        let service = services[0]
        precondition(service["NSMenuItem"] as? [String: String] == ["default": "PandaKit"])
        precondition(service["NSPortName"] as? String == "PandaKit")
        precondition(service["NSMessage"] as? String == "openStudioTool")
        precondition(service["NSUserData"] as? String == "home")
        let context = service["NSRequiredContext"] as! [String: [String]]
        precondition(Set(context["NSApplicationIdentifier"] ?? []) == ["com.bambulab.bambu-studio", "local.pandakit.studio"])

        for language in ["en", "zh-Hans"] {
            let data = try Data(contentsOf: resources.appendingPathComponent("\(language).lproj/ServicesMenu.strings"))
            let titles = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
            precondition(titles == ["PandaKit": "PandaKit"])
        }
        print("PASS single PandaKit home service in Studio, English and Simplified Chinese")
    }
}
