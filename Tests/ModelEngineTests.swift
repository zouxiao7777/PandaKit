import Foundation

@main struct ModelEngineTests {
    static func main() {
        precondition(ModelEngine.resolve(saved: nil, upgrading: false) == .builtin)
        precondition(ModelEngine.resolve(saved: nil, upgrading: true) == .blender)
        for upgrade in [true, false] {
            for choice in [ModelEngine.builtin, .blender] {
                precondition(ModelEngine.resolve(saved: choice.rawValue, upgrading: upgrade) == choice)
            }
        }
        let suite = "PandaKitTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(ModelEngine.preference(in: defaults) == .builtin)
        defaults.set("blender", forKey: ModelEngine.key)
        precondition(ModelEngine.preference(in: UserDefaults(suiteName: suite)!) == .blender)
        defaults.set("builtin", forKey: ModelEngine.key)
        precondition(ModelEngine.preference(in: defaults) == .builtin)
        precondition(Set(ModelEngine.builtin.formats) == ["obj","glb","gltf","stl","ply","3mf","amf"])
        print("PASS fresh install, legacy upgrade, saved choices and common formats")
    }
}
