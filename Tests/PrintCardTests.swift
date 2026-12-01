import AppKit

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
        let fixtures = URL(fileURLWithPath:CommandLine.arguments[2]).deletingLastPathComponent()
        let partial = try MappingReader(fixtures.appendingPathComponent("h3c-partial-selected.png"))
        let partialCards = try partial.read(colors:["#FFFFFF","#FF6A13","#F55A74","#FCE300","#000000"],slots:[0,1,2,3,4])
        precondition(partialCards.map { $0["tray"] as? String } == ["2",nil,"4","9",nil])
        precondition(partialCards[1]["unreadable"] as? Bool == true && partialCards[1]["observedSpoolColor"] != nil)
        precondition(partialCards[4]["unassigned"] as? Bool == true && partialCards[2]["unassigned"] == nil)
        print("PASS selected green-bordered warning, unreadable slot and adjacent red spool remain independent")
        // The orange card still has its project header and frame when its assignment row is blank.
        var obscured = partial
        for y in 58..<112 {
            for x in 235..<325 {
                let offset=4*(y*obscured.width+x)
                for channel in 0..<3 { obscured.pixels[offset+channel]=255 }
            }
        }
        let recovered=try obscured.read(colors:["#FFFFFF","#FF6A13","#F55A74","#FCE300","#000000"],slots:[0,1,2,3,4])
        precondition(recovered[1]["unreadable"] as? Bool == true && recovered[3]["tray"] as? String == "9")
        let blue = try MappingReader(fixtures.appendingPathComponent("h3c-available-blue.png")).pickerAppearance()
        let dimmed = try MappingReader(fixtures.appendingPathComponent("h3c-disabled-support.png")).pickerAppearance()
        precondition(blue?.estimatedRemaining.map { (93...97).contains($0) } == true)
        precondition(dimmed?.estimatedRemaining.map { (22...27).contains($0) } == true)
        let first=PrintAssignment(["tray":"3","color":"#FF6B14"])
        precondition(first.matches(PrintAssignment(["tray":"3","color":"#FF6B15"])), "Repeat screen samples of the same orange spool must save")
        precondition(!first.matches(PrintAssignment(["tray":"6","color":"#FF6B14"])))
        precondition(!first.matches(PrintAssignment(["tray":"3","color":"#0B2989"])))
        precondition(!first.matches(PrintAssignment(["unreadable":true])))
        precondition(blue?.selectable == true && blue?.color == "#0B2989")
        precondition(dimmed?.selectable == false)
        guard let sector=blue?.reelImage, let bytes=Data(base64Encoded:sector),
              let bitmap=NSBitmapImageRep(data:bytes), let crop=bitmap.cgImage else { fatalError("Missing Studio reel sector") }
        let reel=try MappingReader(crop)
        let filled=reel.pixel(reel.width/2+8, reel.height/5)
        let empty=reel.pixel(reel.width/2-5, reel.height/5)
        precondition(filled.hex == "#0B2989" && filled.distance(empty)>100, "Keep both the painted and empty arc from Studio")
        let tile = CGContext(data: nil, width: 208, height: 280, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        tile.setFillColor(gray: 0.97, alpha: 1)
        tile.fill(CGRect(x: 0, y: 0, width: tile.width, height: tile.height))
        let waitingToPaint = try MappingReader(tile.makeImage()!)
        precondition(waitingToPaint.pickerAppearance() == nil, "An unpainted tile must be retried, even when AX already lists its slot")
        precondition(mixedCards.allSatisfy { $0["materialImage"] != nil && $0["nozzleImage"] != nil })
        precondition(cards.allSatisfy { $0["materialImage"] != nil && $0["nozzleImage"] == nil })
        print("PASS enabled and disabled Studio picker tiles, actual spool color and both card layouts")
        print("PASS six H3C cards, duplicate white filaments, unassigned PETG and wrong slice")
        print("PASS compact P1S cards, both AMS labels and measured spool colors")
    }
}
