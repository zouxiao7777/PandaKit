import AppKit
import Darwin

/// Finder, Services and Studio may launch copies from different locations. Elect one
/// process per user and deliver file/URL opens to it even during a simultaneous start.
final class SingleInstance {
    struct Request: Codable {
        let id: UUID
        let urls: [URL]
        let export: [String]?
        init(urls: [URL] = [], export: [String]? = nil) {
            id = UUID()
            self.urls = urls
            self.export = export
        }
    }
    private let directory: URL
    private let lock: Int32
    let primary: Bool
    private let signal = Notification.Name(BuildVariant.current.identifier + ".open-request")
    private var observer: NSObjectProtocol?

    init(directory customDirectory: URL? = nil) throws {
        directory = try customDirectory ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
            .appendingPathComponent(BuildVariant.current.name + "/Launch", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        lock = Darwin.open(directory.appendingPathComponent("instance.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw POSIXError(.EACCES) }
        primary = flock(lock, LOCK_EX | LOCK_NB) == 0
        if !primary && errno != EWOULDBLOCK {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            throw error
        }
    }
    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
        Darwin.close(lock)
    }

    func forward(_ request: Request) throws {
        try JSONEncoder().encode(request).write(to: directory.appendingPathComponent(request.id.uuidString + ".request"), options: .atomic)
        DistributedNotificationCenter.default().postNotificationName(signal, object: nil, userInfo: nil, deliverImmediately: true)
    }

    func observe(_ receive: @escaping (Request) -> Void) {
        let drain = { [weak self] in
            guard let self, let files = try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: [.creationDateKey]) else { return }
            let requests = files.filter { $0.pathExtension == "request" }.sorted {
                ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
                    < ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
            }
            for file in requests {
                let request = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Request.self, from: $0) }
                try? FileManager.default.removeItem(at: file)
                if let request { receive(request) }
            }
        }
        observer = DistributedNotificationCenter.default().addObserver(forName: signal, object: nil, queue: .main) { _ in drain() }
        drain()
    }
    func finish(_ request: Request, error: String?) {
        try? Data((error ?? "").utf8).write(to: replyURL(request), options: .atomic)
    }
    func waitForExport(_ request: Request) throws {
        let url = replyURL(request)
        while !FileManager.default.fileExists(atPath: url.path) {
            if flock(lock, LOCK_EX | LOCK_NB) == 0 { throw NSError(domain: "PandaKit.Export", code: 1, userInfo: [NSLocalizedDescriptionKey: "PandaKit closed before the export completed."]) }
            Thread.sleep(forTimeInterval: 0.15)
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let message = try String(contentsOf: url, encoding: .utf8)
        if !message.isEmpty { throw NSError(domain: "PandaKit.Export", code: 2, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    private func replyURL(_ request: Request) -> URL { directory.appendingPathComponent(request.id.uuidString + ".reply") }
}

final class ForwardLaunch: NSObject, NSApplicationDelegate {
    let instance: SingleInstance
    private var opened = [URL]()
    init(_ instance: SingleInstance) { self.instance = instance }
    func application(_ application: NSApplication, open urls: [URL]) { opened += urls }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            do { try self.instance.forward(.init(urls: self.opened)); exit(0) }
            catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
        }
    }
}
