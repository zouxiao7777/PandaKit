import AppKit

/// A permission-list illustration. Only the PandaKit row contains an app identity.
final class PermissionGuide: NSView {
    override var isFlipped: Bool { true }
    private let title: String
    private let symbol: String
    init(title: String, symbol:String, description:String) {
        self.title=title;self.symbol=symbol
        super.init(frame:NSRect(x:0,y:0,width:212,height:113))
        setAccessibilityElement(true);setAccessibilityRole(.image);setAccessibilityLabel(description)
    }
    required init?(coder:NSCoder) { nil }
    override var intrinsicContentSize:NSSize { NSSize(width:212,height:113) }
    override func draw(_ dirtyRect:NSRect) {
        func fill(_ rect:NSRect,_ color:NSColor,_ radius:CGFloat=0) {
            color.setFill();NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill()
        }
        func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,_ weight:NSFont.Weight = .regular) {
            (text as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color])
        }
        func icon(_ image:NSImage?,_ rect:NSRect) {
            image?.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        let width=bounds.width
        fill(bounds,.separatorColor,8); fill(bounds.insetBy(dx:1,dy:1),.controlBackgroundColor,7)
        icon(NSImage(systemSymbolName:symbol,accessibilityDescription:nil),NSRect(x:8,y:7,width:15,height:15))
        label(title,27,6,title.count>28 ? 10 : 11,.labelColor,.semibold)
        // Pixelated placeholders are built directly, so the guide never embeds another app's name or icon.
        let tones:[CGFloat]=[0.18,0.30,0.23,0.12,0.25]
        for (row,y) in [26,68].enumerated() {
            for col in 0..<3 { for line in 0..<3 {
                fill(NSRect(x:11+col*4,y:y+line*4,width:4,height:4),.secondaryLabelColor.withAlphaComponent(tones[(col+line+row)%5]))
            }}
            for col in 0..<(row==0 ? 12 : 9) { for line in 0..<2 {
                fill(NSRect(x:30+col*4,y:y+2+line*4,width:4,height:4),.secondaryLabelColor.withAlphaComponent(tones[(2*col+line+row)%5]))
            }}
        }
        fill(NSRect(x:5,y:41,width:width-10,height:23),.systemBlue.withAlphaComponent(0.15),4)
        icon(pandaKitMark(side:17),NSRect(x:9,y:44,width:17,height:17))
        label("PandaKit",31,44,12,.labelColor,.medium)
        fill(NSRect(x:width-33,y:47,width:22,height:12),.systemGreen,6)
        fill(NSRect(x:width-22,y:48,width:10,height:10),.white,5)
        fill(NSRect(x:6,y:86,width:width-12,height:1),.separatorColor)
        fill(NSRect(x:8,y:90,width:48,height:18),.quaternaryLabelColor,4)
        label("+",14,88,15,.labelColor,.medium);label("−",38,88,15,.labelColor,.medium)
        fill(NSRect(x:32,y:92,width:1,height:14),.separatorColor)
    }
}
