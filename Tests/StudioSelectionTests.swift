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
        print("PASS single project object without selection, multiple objects, duplicate names and explicit selections")
    }
}
