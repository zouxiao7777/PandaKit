import AppKit
import Vision
import ImageIO

struct PreviewError: LocalizedError {
    let message: UIString
    init(_ zh: String, _ en: String) { message = UIString(zh, en) }
    init(_ text: UIString) { message = text }
    var errorDescription: String? { message.value }
}
struct RGB {
    let r:Int, g:Int, b:Int
    init(_ r:Int,_ g:Int,_ b:Int){self.r=r;self.g=g;self.b=b}
    init?(_ hex:String){guard hex.count == 7,hex.first=="#",let n=Int(hex.dropFirst(),radix:16) else{return nil};self.init(n>>16,(n>>8)&255,n&255)}
    var hex:String {String(format:"#%02X%02X%02X",r,g,b)}
    func distance(_ other:RGB)->Int{max(abs(r-other.r),abs(g-other.g),abs(b-other.b))}
}
private func shape(_ bits:[[Bool]])->[Bool]? {
    let pts=bits.enumerated().flatMap{ y,row in row.indices.filter{row[$0]}.map{($0,y)} }
    guard let l=pts.map({$0.0}).min(),let r=pts.map({$0.0}).max(),let t=pts.map({$0.1}).min(),let b=pts.map({$0.1}).max(),b>t,r>l else{return nil}
    return (0..<32).flatMap{ y in (0..<24).map{ x in bits[t+((2*y+1)*(b-t+1))/64][l+((2*x+1)*(r-l+1))/48] } }
}
private let digits:[(String,[Bool])] = {
    var results=[(String,[Bool])]()
    for weight in [NSFont.Weight.medium,.semibold,.bold] {
        let font=NSFont.systemFont(ofSize:48,weight:weight) as CTFont
        for n in 0...9 {
            var c=UniChar(48+n),g=CGGlyph()
            guard CTFontGetGlyphsForCharacters(font,&c,&g,1),let path=CTFontCreatePathForGlyph(font,g,nil) else{continue}
            var bytes=[UInt8](repeating:0,count:64*64)
            bytes.withUnsafeMutableBytes{ p in
                let ctx=CGContext(data:p.baseAddress,width:64,height:64,bitsPerComponent:8,bytesPerRow:64,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!
                ctx.translateBy(x:4,y:8);ctx.setFillColor(gray:1,alpha:1);ctx.addPath(path);ctx.fillPath()
            }
            if let mask=shape((0..<64).map{ y in (0..<64).map{ bytes[y*64+$0]>120 } }){results.append((String(n),mask))}
        }
    }
    return results
}()
struct Card {
    let x:Int,y:Int,w:Int,source:RGB,target:RGB
    let compact:Bool
    let unassigned:Bool
    let spoolVisible:Bool
}
struct MappingReader {
    let image:CGImage, width:Int,height:Int
    var pixels:[UInt8]
    init(_ url:URL)throws {
        guard let src=CGImageSourceCreateWithURL(url as CFURL,nil),let im=CGImageSourceCreateImageAtIndex(src,0,nil),
              im.width>=5,im.height>=5,im.width<=10000,im.height<=10000,im.width*im.height<=40_000_000 else{throw PreviewError("无法读取窗口截图。", "The window screenshot could not be read.")}
        try self.init(im)
    }
    init(_ im:CGImage)throws {
        image=im;width=im.width;height=im.height
        var bytes=[UInt8](repeating:0,count:width*height*4)
        let ok=bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let c=CGContext(data:raw.baseAddress,width:im.width,height:im.height,bitsPerComponent:8,bytesPerRow:im.width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            c.draw(im,in:CGRect(x:0,y:0,width:im.width,height:im.height));return true
        }
        guard ok else{throw PreviewError("无法读取截图颜色。", "The screenshot colors could not be read.")};pixels=bytes
    }
    func pixel(_ x:Int,_ y:Int)->RGB{let i=4*(y*width+x);return RGB(Int(pixels[i]),Int(pixels[i+1]),Int(pixels[i+2]))}
    func median(_ x:Int,_ y:Int,_ r:Int)->RGB{
        var red=[Int](),green=[Int](),blue=[Int]()
        for j in (y-r)...(y+r){for i in (x-r)...(x+r){let c=pixel(i,j);red.append(c.r);green.append(c.g);blue.append(c.b)}}
        let m=red.count/2;return RGB(red.sorted()[m],green.sorted()[m],blue.sorted()[m])
    }
    /// In the official picker dimmed tiles still expose AXEnabled. Read the slot
    /// label contrast after the popup animation, and the upper arc of the spool.
    func pickerAppearance() -> (selectable:Bool, color:String, reelImage:String, estimatedRemaining:Int?)? {
        guard width >= 32, height >= 32 else { return nil }
        let backdrop = pixel(width/2,height/12)
        guard pixels[4*((height/12)*width+width/2)+3] >= 253, min(backdrop.r,backdrop.g,backdrop.b)>222 else { return nil }
        // AX can publish every button while Studio is still painting a flat tile.
        // Even disabled and white spools have a visible material label below the reel.
        let materialIsVisible = (height/2..<height*4/5).contains { y in
            (width/6..<width*5/6).contains { x in
                pixels[4*(y*width+x)+3] >= 253 && pixel(x,y).distance(backdrop) > 34
            }
        }
        guard materialIsVisible else { return nil }
        let hasLabelInk = (0..<height/4).contains { y in (0..<width/3).contains { x in
            let ink = pixel(x,y); return max(ink.r,ink.g,ink.b)<120
        }}
        let spool = median(Int(Double(width)*0.55),Int(Double(height)*0.24),1)
        // Keep the sector drawn by Studio, including partial white spools and the external reel.
        let side = CGFloat(width) * 0.52
        let reelRect = CGRect(x: (CGFloat(width) - side) / 2, y: CGFloat(height) * 0.365 - side / 2,
                              width: side, height: side).integral
        guard let reel = image.cropping(to: reelRect),
              let png = NSBitmapImageRep(cgImage: reel).representation(using: .png, properties: [:]) else { return nil }
        // Only estimate a percentage when two distinct sectors form one clockwise fill from twelve.
        func arc(_ degree:Int)->RGB {
            let angle=Double(degree)*Double.pi/180, radius=Double(width)*0.158
            return pixel(Int((Double(width)*0.5+sin(angle)*radius).rounded()),
                         Int((Double(height)*0.365-cos(angle)*radius).rounded()))
        }
        let fill=arc(5), empty=arc(355)
        var estimated:Int?
        if fill.distance(empty)>=5, empty.distance(RGB(238,238,238))<=10 {
            let samples=(2..<359).filter { !(84...96).contains($0) }
            let filled=samples.filter { arc($0).distance(fill)<arc($0).distance(empty) }
            let boundary=filled.last ?? 0
            let outliers=samples.filter { degree in
                let sample=arc(degree)
                return min(sample.distance(fill),sample.distance(empty))>4 ||
                       ((degree<=boundary) != (sample.distance(fill)<sample.distance(empty)))
            }
            if boundary>=5 && boundary<=354 && outliers.count<=5 {
                estimated=Int((Double(boundary+1)/3.6).rounded())
            }
        }
        return (hasLabelInk, spool.hex, png.base64EncodedString(),estimated)
    }
    func cards(_ originals:[RGB], includeObscured:Bool=false)->[Card]{
        var found=[Card]()
        func check(_ x:Int,_ y:Int,_ w:Int) {
            guard w>=52,w<=410 else{return}
            let scale=Double(w)/92
            func px(_ t:Double)->Int{x+Int((t*scale).rounded())}
            func py(_ t:Double)->Int{y+Int((t*scale).rounded())}
            guard px(90)<width,py(52)<height,py(-18)>0 else{return}
            // Sample both edges away from the centered material name (e.g. Sup.PLA).
            let orig=median(px(7),py(-6),1)
            guard originals.contains(where:{$0.distance(orig)<15}),median(px(85),py(-6),1).distance(orig)<14 else{return}
            // The wheel has a thin outline on each side of a solid spool swatch.
            let target=median(px(19),py(15),1)
            let uniform = pixel(px(19),py(13)).distance(target)<13 && pixel(px(19),py(17)).distance(target)<13
            let row = py(15), base = pixel(px(3),row)
            var outlines=0
            for dx in 5...26 where pixel(px(Double(dx)),row).distance(base)>48 {outlines+=1}
            let spoolVisible = uniform && outlines>=2
            guard spoolVisible || includeObscured else{return}
            // Distinguish the nozzle row, which has the dashed divider above it.
            let divider = (29...33).contains { offset in
                var changes=0, old=false
                for i in px(8)...px(83) {
                    let ink=pixel(i,py(Double(offset))).distance(base)>25
                    if old != ink { changes+=1;old=ink }
                }
                return changes>=5
            }
            // A second independent anchor is the neutral bottom border at 84 DIP.
            var border=false
            for off in 60...67 where py(Double(off))<height{
                let c=pixel(px(70),py(Double(off)))
                if c.distance(RGB(172,172,172))<14 || c.distance(RGB(0,174,66))<40 {border=true}
            }
            // Single-nozzle P1S cards end just below the AMS row. Hotend
            // cards have another row below it. Check across the card width.
            let compact=(38...47).contains { offset in
                [12,42,76].allSatisfy { x in
                    let c=pixel(px(Double(x)),py(Double(offset)))
                    return ((154...226).contains(c.r) && max(c.r,c.g,c.b)-min(c.r,c.g,c.b)<12)
                        || c.distance(RGB(0,174,66))<40
                }
            }
            // Studio replaces the spool and slot number with a red circled ! for an unassigned filament.
            // A selected warning has a green border. Across its center the ring and
            // the exclamation stem form three separate red strokes with white gaps.
            let unassigned = (11...16).contains { dy in
                var strokes = [[Int]]()
                for dx in 3...32 {
                    let ink = pixel(px(Double(dx)), py(Double(dy)))
                    guard ink.r > 155, ink.r - ink.g > 100, ink.r - ink.b > 100 else { continue }
                    if strokes.last?.last == dx - 1 { strokes[strokes.count - 1].append(dx) }
                    else { strokes.append([dx]) }
                }
                guard strokes.count == 3, strokes.allSatisfy({ $0.count <= 4 }),
                      let left = strokes[0].last, let center = strokes[1].first, let right = strokes[2].first else { return false }
                return (5...12).contains(left) && (13...20).contains(center) && (22...29).contains(right)
                    && center - left >= 3 && right - center >= 4
            }
            guard compact || border || divider || unassigned else{return}
            // Recover an obscured assignment row only inside a recognizable card frame.
            guard spoolVisible || unassigned || (border && divider) || compact else { return }
            if found.contains(where:{abs($0.x-x)<Int(5*scale)+2 && abs($0.y-y)<Int(4*scale)+1}){return}
            found.append(Card(x:x,y:y,w:w,source:orig,target:target,compact:compact,unassigned:unassigned,spoolVisible:spoolVisible))
        }
        for y in 2..<(height-2){
            var start = -1
            for x in 0..<width{
                let i=(y*width+x)*4
                let r=Int(pixels[i]),g=Int(pixels[i+1]),b=Int(pixels[i+2])
                // At 1x the thin divider blends with the white card underneath.
                let match=(158...229).contains(r) && max(r,g,b)-min(r,g,b)<12
                if match && start<0 {start=x}
                if !match && start>=0 {if x-start>=52 {check(start,y,x-start)};start = -1}
            }
            if start>=0 && width-start>=52 {check(start,y,width-start)}
        }
        return found
    }
    func label(_ card:Card)->String?{
        let s=Double(card.w)/92
        let rect = card.compact
            ? CGRect(x:Double(card.x)+37*s,y:Double(card.y)+7*s,width:32*s,height:29*s).integral
            : CGRect(x:Double(card.x)+28*s,y:Double(card.y)+3*s,width:42*s,height:22*s).integral
        let bg=pixel(card.x+Int(69*s),card.y+Int(15*s))
        let x0=card.x+Int((29*s).rounded()),x1=card.x+Int((69*s).rounded())
        let y0=card.y+Int((5*s).rounded()),y1=card.y+Int((25*s).rounded())
        let mask=(y0..<y1).map{y in (x0..<x1).map{x in pixel(x,y).distance(bg)>86}}
        let columns=(0..<(x1-x0)).filter{x in mask.contains{$0[x]}}
        if !card.compact,let start=columns.first,let end=columns.last, end-start<15*Int(ceil(s)),columns.count==end-start+1,let sampled=shape(mask){
            let ranked=digits.map{ ref in (ref.0,zip(ref.1,sampled).filter{$0 != $1}.count)}.sorted{$0.1<$1.1}
            if let first=ranked.first,first.1<164,let second=ranked.first(where:{$0.0 != first.0}),second.1-first.1>18{return first.0}
            if ranked.first?.0=="6" || ranked.first?.0=="9" {return nil}
        }
        guard let cut=image.cropping(to:rect) else{return nil}
        let factor = max(4, Int(ceil(120.0 / Double(cut.height))))
        guard let ctx=CGContext(data:nil,width:cut.width*factor,height:cut.height*factor,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else{return nil}
        ctx.interpolationQuality = .high
        ctx.draw(cut,in:CGRect(x:0,y:0,width:cut.width*factor,height:cut.height*factor))
        guard let enlarged=ctx.makeImage() else{return nil}
        let req=VNRecognizeTextRequest();req.recognitionLevel = .accurate;req.usesLanguageCorrection=false;req.recognitionLanguages=["en-US"]
        try? VNImageRequestHandler(cgImage:enlarged,orientation:.up).perform([req])
        for ob in req.results ?? []{
            guard let candidate=ob.topCandidates(1).first else{continue}
            // Vision can return a Cyrillic capital A for the identical AMS prefix.
            let v=candidate.string.trimmingCharacters(in:.whitespacesAndNewlines)
                .replacingOccurrences(of:"А", with:"A")
            if v.range(of:"^(?:[A-Z]{0,2}[- ]?[0-9]{1,2}|HT-[A-Z]|[0-9]-Ext)$",options:.regularExpression) != nil{return v}
        }
        return nil
    }
    /// Read the name in the selected-printer tile below the Printer heading, not the model or job name.
    func selectedPrinterName() -> String? {
        let request=VNRecognizeTextRequest()
        request.recognitionLanguages=["zh-Hans","en-US"];request.usesLanguageCorrection=false
        request.regionOfInterest=CGRect(x:0.16,y:0.50,width:0.80,height:0.45)
        guard (try? VNImageRequestHandler(cgImage:image).perform([request])) != nil else { return nil }
        let lines=(request.results ?? []).compactMap { line -> (String,CGRect)? in
            guard let text=line.topCandidates(1).first?.string else {return nil}
            return (text.trimmingCharacters(in:.whitespaces),line.boundingBox)
        }
        let headings=lines.filter { item in
            let label=item.0.trimmingCharacters(in:CharacterSet(charactersIn:" ?？ⓘ")).lowercased()
            return ["打印机","printer"].contains(label)
        }
        guard headings.count==1,let header=headings.first?.1 else {return nil}
        let candidates=lines.filter { _,box in
            let below=header.midY-box.midY
            return below>header.height && below<8*header.height && box.minX>header.minX && box.minX<header.minX+0.23
        }.sorted { $0.1.midY>$1.1.midY }
        return candidates.first?.0
    }
    func verifyWeight(_ grams:Double,_ first:Card)throws{
        let w=CGFloat(first.w),left=CGFloat(first.x),bottom=CGFloat(first.y)-w*0.45
        let box=CGRect(x:left+w*0.5,y:max(0,bottom-w*4.5),width:w*6.2,height:min(bottom,w*4.5)).intersection(CGRect(x:0,y:0,width:width,height:height))
        guard box.width>0,box.height>0,let crop=image.cropping(to:box) else{throw PreviewError("发送窗口中未找到预计克重。请完整显示当前任务后再读取。", "The estimated weight is missing. Show the entire send dialog and read again.")}
        let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate;request.recognitionLanguages=["en-US"];request.usesLanguageCorrection=false
        try VNImageRequestHandler(cgImage:crop,orientation:.up).perform([request])
        let pattern=try NSRegularExpression(pattern:#"(?i)([0-9]+(?:[.,][0-9]+)?)\s*g(?:\s|$)"#)
        for item in request.results ?? []{for t in item.topCandidates(2){
            let s=t.string as NSString
            for m in pattern.matches(in:t.string,range:NSRange(location:0,length:s.length)){
                if let n=Double(s.substring(with:m.range(at:1)).replacingOccurrences(of:",",with:".")),abs(n-grams)<=0.025+Double(24)*0.005{return}
            }
        }}
        throw PreviewError("窗口预计克重与所选切片未匹配（切片约 "+String(format:"%.2f g",grams)+"）。请选对项目或打印盘，并让截图包含预计耗材重量。", "The estimated weight does not match this slice (about "+String(format:"%.2f g",grams)+"). Check the project and plate and include the estimated weight in the screenshot.")
    }
    func read(colors:[String],slots:[Int],grams:Double?=nil)throws->[[String:Any]]{
        guard !slots.isEmpty,slots.allSatisfy({colors.indices.contains($0)}) else{throw PreviewError("切片没有可用于校验的耗材编号。", "The slice contains no filament IDs to verify.")}
        let expected=try slots.map{guard let c=RGB(colors[$0]) else{throw PreviewError("项目色无效。", "Invalid project filament color.")};return c}
        func matchingRows(_ candidates:[Card]) -> [[Card]] {
            // Align in screen reading order. A complete matching table is required,
            // including support-only tools and duplicate project colours.
            let sorted=candidates.sorted{$0.y==$1.y ? $0.x<$1.x : $0.y<$1.y}
            var rows=[[Card]]()
            for c in sorted {
                if let k=rows.indices.last,abs(rows[k][0].y-c.y)<max(3,c.w/15){rows[k].append(c)}else{rows.append([c])}
            }
            let ordered=rows.flatMap{$0.sorted{$0.x<$1.x}}
            var matches=[[Card]]()
            if ordered.count>=expected.count{
                for i in 0...(ordered.count-expected.count){
                    let group=Array(ordered[i..<(i+expected.count)])
                    if zip(group,expected).allSatisfy({$0.source.distance($1)<15}) && group.allSatisfy({abs($0.w-group[0].w)<max(9,group[0].w/13)}) {matches.append(group)}
                }
            }
            return matches
        }
        var matches = matchingRows(cards(expected))
        if matches.isEmpty { matches = matchingRows(cards(expected,includeObscured:true)) }
        guard matches.count==1 else{throw PreviewError("未能唯一匹配全部 \(slots.count) 张耗材卡。请让发送窗口完整显示所有耗材卡，再点「读取耗材」。", "Could not match all \(slots.count) filament cards uniquely. Show every card and read again.")}
        if let g=grams{try verifyWeight(g,matches[0][0])}
        var trayColors=[String:RGB](), conflicts=Set<String>()
        var cards = zip(slots,matches[0]).map { slot,c -> [String:Any] in
            let scale = CGFloat(c.w) / 92
            func crop(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> String? {
                let box = CGRect(x: CGFloat(c.x)+x*scale, y: CGFloat(c.y)+y*scale, width: w*scale, height: h*scale)
                guard let part = image.cropping(to: box.integral) else { return nil }
                return NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:])?.base64EncodedString()
            }
            var result: [String:Any] = ["slot":slot,"clickX":(CGFloat(c.x)+CGFloat(c.w)*0.8)/CGFloat(width),
                                        "clickY":(CGFloat(c.y)+15*scale)/CGFloat(height)]
            result["materialImage"] = crop(2,-18,88,17)
            if !c.compact { result["nozzleImage"] = crop(2,33,88,27) }
            if c.unassigned { result["unassigned"] = true; return result }
            guard c.spoolVisible, let label=label(c) else {
                result["unreadable"] = true
                if c.spoolVisible { result["observedSpoolColor"] = c.target.hex }
                return result
            }
            if let other=trayColors[label],other.distance(c.target)>12 { conflicts.insert(label) }
            trayColors[label]=c.target
            result["color"] = c.target.hex; result["tray"] = label
            return result
        }
        for i in cards.indices {
            if let tray = cards[i]["tray"] as? String, conflicts.contains(tray) {
                cards[i]["tray"] = nil
                cards[i]["observedSpoolColor"] = cards[i]["color"]
                cards[i]["color"] = nil
                cards[i]["unreadable"] = true
            }
        }
        return cards
    }
}
