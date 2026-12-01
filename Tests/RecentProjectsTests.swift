import Foundation

@main struct RecentProjectsTests {
    static func main() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let domain = "test.PandaKit." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let config = scratch.appendingPathComponent("BambuStudio.conf")
        let history = RecentProjects(defaults: defaults, studioConfig: config)
        func file(_ name: String) -> URL { scratch.appendingPathComponent(name).resolvingSymlinksInPath() }
        let models = (1...13).map { file("project-\($0).3mf") }
        for model in models { try Data().write(to: model) }
        let alias = file("alias.3mf")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: models[0])
        func studio(_ list: [URL]) throws {
            let entries = Dictionary(uniqueKeysWithValues: list.enumerated().map { (String(format: "%03d", $0.offset+1), $0.element.path) })
            try JSONSerialization.data(withJSONObject: ["recent_projects": entries]).write(to: config)
        }
        precondition(history.list().isEmpty)
        try studio([models[0],file("deleted.3mf"),alias,file("model.stl")] + models.dropFirst())
        precondition(history.list() == Array(models.prefix(10)))
        precondition(history.list(used: models[12]).first == models[12])
        let reopened = RecentProjects(defaults: defaults, studioConfig: config)
        precondition(reopened.list().first == models[12])
        try studio([models[5]] + models.filter { $0 != models[5] })
        precondition(Array(history.list().prefix(2)) == [models[5], models[12]])
        try Data("incomplete".utf8).write(to: config)
        precondition(history.list().count == 10 && history.list()[0] == models[5])
        try FileManager.default.removeItem(at: models[5])
        precondition(!history.list().contains(models[5]))
        print("PASS recent 3MF ordering, deduplication, ten-project limit, persistence and missing files")
    }
}
