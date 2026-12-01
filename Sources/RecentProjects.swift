import Foundation

struct RecentProjects {
    let defaults: UserDefaults
    let studioConfig: URL
    private let key = "workspaceProjectHistory"

    static func file(_ url: URL?) -> URL? {
        guard let url, url.isFileURL, url.pathExtension.lowercased() == "3mf" else { return nil }
        let file = url.standardizedFileURL.resolvingSymlinksInPath()
        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return file
    }

    func list(used: URL? = nil) -> [URL] {
        let saved = defaults.dictionary(forKey: key) as? [String: [String]] ?? [:]
        let previous = saved["studio"] ?? []
        let data = try? Data(contentsOf: studioConfig)
        let config = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let entries = config?["recent_projects"] as? [String: String]
        let studio = entries.map { paths in paths.keys.sorted().compactMap { paths[$0] } } ?? previous

        // Studio moves newly used files to the front. Only that prefix should
        // displace projects used in PandaKit since the last list refresh.
        var end = previous.endIndex
        var changed = studio.count
        for path in studio.reversed() {
            guard let index = previous[..<end].lastIndex(of: path) else { break }
            changed -= 1
            end = index
        }
        var candidates = Self.file(used).map { [$0.path] } ?? []
        candidates += studio.prefix(changed)
        candidates += saved["files"] ?? []
        candidates += studio
        var seen = Set<URL>()
        var result = [URL]()
        for path in candidates where path.hasPrefix("/") {
            guard let file = Self.file(URL(fileURLWithPath: path)), seen.insert(file).inserted else { continue }
            result.append(file)
            if result.count == 10 { break }
        }
        let updated = ["files": result.map(\.path), "studio": studio]
        if updated != saved { defaults.set(updated, forKey: key) }
        return result
    }
}
