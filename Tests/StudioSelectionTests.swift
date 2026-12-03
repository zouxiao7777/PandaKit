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

        let unreadableRow = EditTarget(pid: 1, projectIdentity: "test", names: [], selectedRows: [[]])
        precondition(unreadableRow.matchedIDs(in: [lighthouse]) == ["14"])
        precondition(unreadableRow.matchedIDs(in: both).isEmpty)

        let caption = EditTarget(pid: 1, projectIdentity: "test", names: ["Roof"])
        precondition(caption.matchedIDs(in: both) == ["15"])
        precondition(caption.matchedIDs(in: [lighthouse]).isEmpty)
        precondition(caption.matchedIDs(in: [roof, ["id": "16", "name": "Roof"]]).isEmpty)

        let rows = EditTarget(pid: 1, projectIdentity: "test", names: [], selectedRows: [["Roof"], ["Harbor-Light"]])
        precondition(rows.matchedIDs(in: both) == ["14", "15"])
        precondition(rows.matchedIDs(in: [lighthouse]).isEmpty)
        let longName = ["id": "17", "name": "Lighthouse lantern roof.stl"]
        let truncated = EditTarget(pid: 1, projectIdentity: "test", names: ["Lighthouse…roof.stl"])
        precondition(truncated.matchedIDs(in: [roof, longName]) == ["17"])
        let similar = ["id": "18", "name": "Lighthouse glass roof.stl"]
        precondition(truncated.matchedIDs(in: [longName, similar]).isEmpty)
        let truncatedRows = EditTarget(pid: 1, projectIdentity: "test", names: [],
                                      selectedRows: [["Roof"], ["Light house lan..."]])
        precondition(truncatedRows.matchedIDs(in: [longName, similar, roof]) == ["17", "15"])
        precondition(truncatedRows.matchedIDs(in: [longName, roof, ["id": "19", "name": "Lighthouse lantern base"]]).isEmpty)
        let incomplete = EditTarget(pid: 1, projectIdentity: "test", names: [], selectedRows: [["Roof"], []])
        precondition(incomplete.matchedIDs(in: both).isEmpty)
        let allClipped = EditTarget(pid: 1, projectIdentity: "test", names: ["…"])
        precondition(allClipped.matchedIDs(in: [longName]).isEmpty)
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
        print("PASS single and multiple Studio selections, abbreviated labels, ambiguous and unreadable rows, project identity")
    }
}
