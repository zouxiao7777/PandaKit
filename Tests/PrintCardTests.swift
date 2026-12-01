import Foundation

@main enum PrintCardTests {
    static func main() throws {
        let reader = try MappingReader(URL(fileURLWithPath: CommandLine.arguments[1]))
        let cards = try reader.read(colors: ["#E53935", "#147BC5"], slots: [0, 1])
        precondition(cards.compactMap { $0["tray"] as? String } == ["A1", "A3"])
        precondition(cards.compactMap { $0["color"] as? String } == ["#F4EE2C", "#FFFFFF"])
        let mixed = try MappingReader(URL(fileURLWithPath: CommandLine.arguments[2]))
        let colors = ["#FFFFFF", "#FF6A13", "#F55A74", "#000000", "#FFFFFF", "#E24585"]
        let mixedCards = try mixed.read(colors: colors, slots: Array(colors.indices))
        precondition(mixedCards.compactMap { $0["slot"] as? Int } == Array(colors.indices))
        precondition(mixedCards.map { $0["tray"] as? String } == ["2", "3", "4", nil, "9", "5"])
        precondition(mixedCards[3]["unassigned"] as? Bool == true && mixedCards[3]["color"] == nil)
        precondition((try? mixed.read(colors: Array(colors.reversed()), slots: Array(colors.indices))) == nil)
        print("PASS six H3C cards, duplicate white filaments, unassigned PETG and wrong slice")
        print("PASS compact P1S cards, both AMS labels and measured spool colors")
    }
}
