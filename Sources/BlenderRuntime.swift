import AppKit

struct BlenderRuntime {
    let executable: URL
    let python: URL
    let version: String

    init?(bundle: URL) {
        let manager = FileManager.default
        let binary = bundle.appendingPathComponent("Contents/MacOS/Blender")
        guard manager.isExecutableFile(atPath: binary.path),
              let info = Bundle(url: bundle)?.infoDictionary,
              info["CFBundleIdentifier"] as? String == "org.blenderfoundation.blender",
              let release = info["CFBundleShortVersionString"] as? String,
              release.compare("4.5", options: .numeric) != .orderedAscending else { return nil }
        self.version = release
        let resources = bundle.appendingPathComponent("Contents/Resources")
        let versions = (try? manager.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        for version in versions.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }) {
            let directory = version.appendingPathComponent("python/bin")
            let tools = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            if let interpreter = tools.first(where: {
                $0.lastPathComponent.range(of: #"^python3(\.[0-9]+)?$"#, options: .regularExpression) != nil &&
                manager.isExecutableFile(atPath: $0.path)
            }) {
                executable = binary
                python = interpreter
                return
            }
        }
        return nil
    }

    static func installed() -> BlenderRuntime? {
        let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: "org.blenderfoundation.blender")
        let apps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let candidates = [URL(fileURLWithPath:"/Applications/Blender.app"),
                          apps.appendingPathComponent("Blender.app"),
                          apps.appendingPathComponent("Blender 5.0.1.app")] + registered.filter {
            !$0.path.contains("/.Trash/") && (try? $0.resourceValues(forKeys:[.volumeIsReadOnlyKey]).volumeIsReadOnly) != true
        }
        return candidates.lazy.compactMap { BlenderRuntime(bundle:$0) }.first
    }
}

enum ModelEngine: String {
    case builtin, blender

    static let key = "modelEngine"
    static var domain: String { BuildVariant.current.identifier }

    static func resolve(saved: String?, upgrading: Bool) -> Self {
        saved.flatMap(Self.init(rawValue:)) ?? (upgrading ? .blender : .builtin)
    }

    static var current: Self { preference(in: .standard) }

    static func preference(in defaults: UserDefaults) -> Self {
        return resolve(saved: defaults.string(forKey: key), upgrading: false)
    }

    static var commonFormats: [String] { ["obj", "glb", "gltf", "stl", "ply", "3mf", "amf"] }
    var formats: [String] { Self.commonFormats + (self == .blender ? ["fbx", "svg", "step", "stp"] : []) }
}
