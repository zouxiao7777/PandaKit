import Foundation

@main enum PrintCardTests {
    static func main() throws {
        let reader = try MappingReader(URL(fileURLWithPath: CommandLine.arguments[1]))
        let cards = try reader.read(colors: ["#E53935", "#147BC5"], slots: [0, 1])
        precondition(cards.compactMap { $0["tray"] as? String } == ["A1", "A3"])
        precondition(cards.compactMap { $0["color"] as? String } == ["#F4EE2C", "#FFFFFF"])
        print("PASS compact P1S cards, both AMS labels and measured spool colors")
    }
}
