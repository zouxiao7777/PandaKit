import Foundation

enum BuildVariant {
    case standard, preview

    static var current: Self {
        Bundle.main.object(forInfoDictionaryKey: "PandaKitPreview") as? Bool == true ? .preview : .standard
    }
    var identifier: String { self == .preview ? "local.pandakit.launcher.preview" : "local.pandakit.launcher" }
    var name: String { self == .preview ? "PandaKit Preview" : "PandaKit" }
}
