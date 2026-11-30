import Foundation
@main enum SingleInstanceTests {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let primary = try SingleInstance(directory: dir)
        let second = try SingleInstance(directory: dir)
        precondition(primary.primary && !second.primary)
        let url = URL(string: "pandakit://check?pid=1234")!
        let request = SingleInstance.Request(urls: [url])
        try second.forward(request)
        var received = [UUID]()
        primary.observe { command in
            precondition(command.urls == [url])
            received.append(command.id)
        }
        precondition(received == [request.id])
        let other = SingleInstance.Request(urls: [url])
        try second.forward(other)
        let deadline = Date().addingTimeInterval(3)
        while received.count == 1 && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
        }
        precondition(received == [request.id, other.id])
        primary.finish(other, error: nil)
        try second.waitForExport(other)
        withExtendedLifetime(primary) {}
        print("PASS singleton election, cold and warm forwarding and export acknowledgement")
    }
}
