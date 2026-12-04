import Foundation

@main
enum InstallerRoundTrip {
    static func main() throws {
        let args = CommandLine.arguments
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("PandaKit-Test-" + UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }
        let installer = Installation(directory: directory)
        let payload = URL(fileURLWithPath: args[1])
        let sentinel = directory.appendingPathComponent("Existing Project.3mf")
        try Data("unchanged".utf8).write(to: sentinel)
        try installer.install(payload: payload)
        precondition(installer.installedVersion() == args[2])
        try installer.install(payload: payload)
        try installer.uninstall()
        try installer.uninstall()
        precondition(!manager.fileExists(atPath: installer.destination.path))
        if args.count == 4 {
            try manager.copyItem(at: URL(fileURLWithPath: args[3]), to: installer.destination)
            precondition(installer.installedVersion() != args[2])
            try installer.install(payload: payload)
            precondition(installer.installedVersion() == args[2])
            try installer.uninstall()
        }
        try manager.createSymbolicLink(at: installer.destination, withDestinationURL: sentinel)
        do { try installer.install(payload: payload); fatalError("Replaced unrelated link") }
        catch is InstallationError { }
        do { try installer.uninstall(); fatalError("Deleted unrelated link") }
        catch is InstallationError { }
        let remaining = try Data(contentsOf: sentinel)
        precondition(remaining == Data("unchanged".utf8))
        print("PASS fresh install, reinstall, uninstall, absent install, optional upgrade, foreign-path protection, neighboring model")
    }
}
