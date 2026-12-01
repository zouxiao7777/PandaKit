import AppKit

/// A bundle of filament strands across the header, drawn at the window's native scale.
final class HomeBackdrop: NSView {
    static let headerHeight: CGFloat = 91

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let paper = dark ? NSColor(white: 0.13, alpha: 1) : NSColor(red: 0.98, green: 0.98, blue: 0.96, alpha: 1)
        let sage = dark ? NSColor(red: 0.13, green: 0.19, blue: 0.17, alpha: 1) : NSColor(red: 0.86, green: 0.93, blue: 0.88, alpha: 1)
        paper.setFill()
        dirtyRect.fill()
        let header = NSRect(x: 0, y: 0, width: bounds.width, height: Self.headerHeight)
        guard dirtyRect.intersects(header) else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: header).addClip()
        NSGradient(starting: paper, ending: sage)?.draw(in: header, angle: 0)

        let edge = bounds.maxX
        let colors: [NSColor] = [.systemTeal, .systemGreen, .systemYellow, .systemOrange, .systemPink]
        for (index, color) in colors.enumerated() {
            let offset = CGFloat(index) * 7
            let strand = NSBezierPath()
            strand.move(to: NSPoint(x: edge - 278, y: -12 - offset))
            strand.curve(to: NSPoint(x: edge - 127, y: 44 + offset),
                         controlPoint1: NSPoint(x: edge - 222, y: -16 - offset),
                         controlPoint2: NSPoint(x: edge - 207, y: 82 + offset))
            strand.curve(to: NSPoint(x: edge + 16, y: 17 + offset),
                         controlPoint1: NSPoint(x: edge - 69, y: 13 + offset),
                         controlPoint2: NSPoint(x: edge - 55, y: -6 + offset))
            strand.lineWidth = 3.5
            color.withAlphaComponent(dark ? 0.64 : 0.68).setStroke()
            strand.stroke()
        }
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: header.maxY - 0.5, width: bounds.width, height: 0.5).fill()
    }
}
