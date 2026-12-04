import AppKit
import Darwin

struct InstallationError: LocalizedError {
    let zh: String
    let en: String
    var errorDescription: String? {
        (Locale.preferredLanguages.first?.hasPrefix("zh") == true) ? zh : en
    }
}

struct Installation {
    let directory: URL
    var variant: BuildVariant = .current
    let manager = FileManager.default
    var destination: URL { directory.appendingPathComponent(variant.name + ".app") }

    func installedVersion() -> String? {
        guard let plist = try? info(destination), plist["CFBundleIdentifier"] as? String == variant.identifier else { return nil }
        return plist["CFBundleShortVersionString"] as? String
    }

    private func info(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
    }

    @discardableResult
    private func inspectDestination() throws -> Bool {
        guard let attributes = try? manager.attributesOfItem(atPath: destination.path) else {
            if (try? manager.contentsOfDirectory(atPath: directory.path))?.contains(destination.lastPathComponent) == true {
                throw CocoaError(.fileReadNoPermission)
            }
            return false
        }
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              installedVersion() != nil else {
            throw InstallationError(zh: "安装位置有其他文件，请先移开。", en: "Another item occupies the installation path. Move it first.")
        }
        return true
    }

    func install(payload: URL) throws {
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try locked { try installWhileLocked(payload) }
    }

    private func installWhileLocked(_ payload: URL) throws {
        let stage = directory.appendingPathComponent(".pandakit-install-" + UUID().uuidString)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: stage) }
        try run("/usr/bin/ditto", ["-x", "-k", payload.path, stage.path])
        let newApp = stage.appendingPathComponent("PandaKit.app")
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
        let executables = ["Contents/Resources/Runtime/bin/python3", "Contents/MacOS/plate-paths", "Contents/Resources/Engine/regions", "Contents/Resources/Engine/color-mixer", "Contents/Resources/Engine/device-reader"]
        let pages = ["Contents/Resources/Engine/builtin_model.py", "Contents/Resources/PrintCheck/index.html", "Contents/Resources/Web/import.html", "Contents/Resources/Engine/project.py"]
        guard try info(newApp)["CFBundleIdentifier"] as? String == variant.identifier,
              executables.allSatisfy({ manager.isExecutableFile(atPath: newApp.appendingPathComponent($0).path) }),
              pages.allSatisfy({ manager.isReadableFile(atPath: newApp.appendingPathComponent($0).path) }) else {
            throw InstallationError(zh: "安装包缺少 PandaKit 功能模块。", en: "The installation package is missing a PandaKit module.")
        }
        if try inspectDestination() {
            guard installedTools().isEmpty else {
                throw InstallationError(zh: "请先保存工作并退出 PandaKit，再重试更新。",
                                        en: "Save your work and quit PandaKit before retrying the update.")
            }
            if renameatx_np(AT_FDCWD, newApp.path, AT_FDCWD, destination.path, UInt32(RENAME_SWAP)) != 0 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        } else { try manager.moveItem(at: newApp, to: destination) }
    }

    private func installedTools() -> [NSRunningApplication] {
        let path = destination.resolvingSymlinksInPath().standardizedFileURL
        return NSWorkspace.shared.runningApplications.filter {
            guard let url = $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL else { return false }
            return url.path == path.path || url.path.hasPrefix(path.path + "/Contents/Helpers/")
        }
    }

    private func stopInstalledTools() throws {
        let ours = installedTools()
        if ours.contains(where: { $0.bundleIdentifier != variant.identifier }) {
            throw InstallationError(zh: "请先保存配色工作并退出 PandaKit 的配色和核对窗口，然后重试。",
                                    en: "Save your work and quit the PandaKit color and print-check apps, then try again.")
        }
        for launcher in ours {
            _ = launcher.terminate()
            let deadline = Date().addingTimeInterval(5)
            while !launcher.isTerminated && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
            if !launcher.isTerminated {
                throw InstallationError(zh: "请先退出菜单栏的 PandaKit，再重试。", en: "Quit PandaKit from the menu bar and try again.")
            }
        }
    }

    func uninstall() throws {
        guard manager.fileExists(atPath: directory.path) else { return }
        try locked {
            guard try inspectDestination() else { return }
            try stopInstalledTools()
            try manager.trashItem(at: destination, resultingItemURL: nil)
        }
    }

    private func locked(_ work: () throws -> Void) throws {
        let descriptor = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { flock(descriptor, LOCK_UN) }
        try work()
    }

    private func run(_ path: String, _ args: [String]) throws {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: path)
        command.arguments = args
        try command.run()
        command.waitUntilExit()
        if command.terminationStatus != 0 {
            throw InstallationError(zh: "安装包未通过校验，请重新获取安装包。", en: "Package verification failed. Get a fresh installer.")
        }
    }
}
