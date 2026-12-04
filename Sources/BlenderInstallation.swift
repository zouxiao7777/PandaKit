import AppKit
import CryptoKit

private struct BlenderSetupError: LocalizedError {
    let zh: String
    let en: String
    var errorDescription: String? { Locale.preferredLanguages.first?.hasPrefix("zh") == true ? zh : en }
}

final class BlenderCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var runningProcess: Process?

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if let runningProcess, runningProcess.isRunning { runningProcess.terminate() }
    }

    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
    }

    func launch(_ process: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
        try process.run()
        runningProcess = process
    }
}

enum BlenderInstallation {
    static let source = "https://download.blender.org/release/Blender5.0/blender-5.0.1-macos-arm64.dmg"
    static let digest = "102a81ddee5346c96339c6a529069a2d52df05f330eb9bfd431c8dd79fb4afb6"

    static func ensureInstalled(in directory: URL, cancellation: BlenderCancellation = BlenderCancellation()) throws {
        guard BlenderRuntime.installed() == nil else { return }
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: temp) }
        let image = temp.appendingPathComponent("Blender.dmg")
        try run("/usr/bin/curl", ["--disable", "--fail", "--location", "--proto", "=https", "--proto-redir", "=https", "--silent", "--show-error", "--retry", "2", "--connect-timeout", "20", "--max-time", "1800", "--output", image.path, source], cancellation: cancellation)
        try install(image: image, in: directory, cancellation: cancellation)
    }

    static func install(image: URL, in directory: URL, cancellation: BlenderCancellation = BlenderCancellation()) throws {
        try cancellation.check()
        let data = try Data(contentsOf: image, options:.mappedIfSafe)
        guard SHA256.hash(data:data).map({ String(format:"%02x",$0) }).joined() == digest else {
            throw BlenderSetupError(zh:"Blender 下载文件校验失败。", en:"The Blender download failed verification.")
        }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories:true)
        let standard = directory.appendingPathComponent("Blender.app")
        if BlenderRuntime(bundle:standard) != nil { return }
        let target = manager.fileExists(atPath: standard.path) ? directory.appendingPathComponent("Blender 5.0.1.app") : standard
        if BlenderRuntime(bundle:target) != nil { return }
        let stage = directory.appendingPathComponent(".pandakit-blender-" + UUID().uuidString)
        let mount = stage.appendingPathComponent("volume")
        try manager.createDirectory(at: stage, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        defer { try? manager.removeItem(at: stage) }
        try cancellation.check()
        try run("/usr/bin/hdiutil", ["attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", mount.path]) }
        let copy = stage.appendingPathComponent("Blender.app")
        try run("/usr/bin/ditto", [mount.appendingPathComponent("Blender.app").path, copy.path])
        guard BlenderRuntime(bundle:copy) != nil else {
            throw BlenderSetupError(zh:"下载的 Blender 缺少配色所需的 Python。",en:"The Blender download is missing its bundled Python.")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", copy.path])
        try cancellation.check()
        do { try manager.moveItem(at:copy, to:target) } catch {
            guard BlenderRuntime(bundle:target) != nil else { throw error }
        }
        LSRegisterURL(target as CFURL, true)
    }

    private static func run(_ command: String, _ arguments: [String], cancellation: BlenderCancellation? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:command)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        if let cancellation { try cancellation.launch(process) } else { try process.run() }
        let message = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try cancellation?.check()
        if process.terminationStatus != 0 {
            let detail = String(decoding:message.suffix(400), as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
            throw BlenderSetupError(zh:"Blender 安装失败。 " + detail, en:"Blender installation failed. " + detail)
        }
    }
}
