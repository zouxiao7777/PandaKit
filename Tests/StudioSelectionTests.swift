import Foundation

@main
enum StudioSelectionTests {
    static func main() {
        let lighthouse = ["id": "14", "name": "Harbor-Light"]
        let roof = ["id": "15", "name": "Roof"]
        let both = [lighthouse, roof]
        let unreported = EditTarget(pid: 1, projectIdentity: "test", names: [], selectedRows: [])
        precondition(unreported.matchedIDs(in: [lighthouse]) == ["14"])
        precondition(unreported.matchedIDs(in: []).isEmpty)
        precondition(unreported.matchedIDs(in: both).isEmpty)

        let caption = EditTarget(pid: 1, projectIdentity: "test", names: ["Roof"])
        precondition(caption.matchedIDs(in: both) == ["15"])
        precondition(caption.matchedIDs(in: [lighthouse]).isEmpty)
        precondition(caption.matchedIDs(in: [roof, ["id": "16", "name": "Roof"]]).isEmpty)

        let rows = EditTarget(pid: 1, projectIdentity: "test", names: [], selectedRows: [["Roof"], ["Harbor-Light"]])
        precondition(rows.matchedIDs(in: both) == ["14", "15"])
        precondition(rows.matchedIDs(in: [lighthouse]).isEmpty)
        func fixture(_ pid: pid_t, _ session: String, _ name: String?) -> StudioProject {
            StudioProject(config: nil, origin: name.map { URL(fileURLWithPath: "/projects/" + $0) },
                          title: name ?? "", pid: pid, session: URL(fileURLWithPath: "/sessions/" + session))
        }
        let untitled = fixture(41, "new", nil), saved = fixture(41, "new", "Saved.3mf")
        let other = fixture(72, "other", "Other.3mf"), unrelated = fixture(41, "reopened", "Different.3mf")
        precondition(StudioProject.destination(in: [other, saved], pid: 41, identity: untitled.identity, previous: untitled)?.identity == saved.identity)
        precondition(StudioProject.destination(in: [other, unrelated], pid: 41, identity: saved.identity, previous: saved) == nil)
        precondition(StudioProject.destination(in: [other, saved], pid: 72, identity: other.identity, previous: saved)?.pid == 72)
        precondition(StudioProject.destination(in: [other, saved], pid: 41, identity: other.identity, previous: other) == nil)
        print("PASS single project object without selection, multiple objects, duplicate names and explicit selections")
    }
}
