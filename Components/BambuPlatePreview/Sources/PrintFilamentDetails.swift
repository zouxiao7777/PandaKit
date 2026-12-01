import Foundation

/// Studio's installed color catalog and the printer are independent of the slicer's project tool numbers.
enum PrintFilamentDetails {
    private static let catalog: [[String:Any]] = {
        let paths = [SessionPresets.support.appendingPathComponent("system"),
                     (try? DeviceFilaments.studio())?.appendingPathComponent("Contents/Resources/profiles")]
        for root in paths.compactMap({$0}) {
            let path = root.appendingPathComponent("BBL/filament/filaments_color_codes.json")
            if let file = try? json(path) as? [String:Any], let entries = file["data"] as? [[String:Any]] { return entries }
        }
        return []
    }()

    private static func detail(id: String, color: String, name: String, registered: Any? = nil,
                               colors: [String] = [], product: String? = nil) -> [String:Any] {
        var result: [String:Any] = ["color":color,"name":name]
        let products = id.isEmpty ? [] : catalog.filter { $0["fila_id"] as? String == id }
        if name.isEmpty, let type = Set(products.compactMap { $0["fila_type"] as? String }).only {
            result["name"] = "Bambu " + type
        }
        func rgba(_ s:String)->String {
            let hex=s.trimmingCharacters(in:CharacterSet(charactersIn:"#")).uppercased()
            return hex.count == 6 ? hex+"FF" : hex
        }
        let codes = (colors.isEmpty ? [color] : colors).map(rgba)
        var matches = products.filter { ($0["fila_color"] as? [String])?.map(rgba) == codes }
        if let product, !product.isEmpty {
            let specific = matches.filter { $0["fila_color_code"] as? String == product || $0["color_code"] as? String == product }
            if !specific.isEmpty { matches = specific }
        }
        if let explicit = registered as? String, !explicit.isEmpty { result["colorName"] = explicit }
        else if let explicit = registered as? [String:String], !explicit.isEmpty { result["colorName"] = explicit }
        else if let first = matches.first?["fila_color_name"] as? [String:String],
                matches.allSatisfy({ $0["fila_color_name"] as? [String:String] == first }) {
            result["colorName"] = first.filter { ["zh","en"].contains($0.key) }
        }
        return result
    }

    static func project(_ header: Header) -> [[String:Any]] {
        header.colors.enumerated().map { index, color in
            func at(_ list:[String])->String { list.indices.contains(index) ? list[index] : "" }
            return detail(id:at(header.filamentIDs), color:color, name:at(header.presets),
                          registered:at(header.colorNames))
        }
    }

    private static func deviceNameMatches(_ device:[String:Any],displayed:String)->Bool {
        let name=device["name"] as? String ?? ""
        if name.caseInsensitiveCompare(displayed) == .orderedSame { return true }
        guard device["current"] as? Bool == true, name==device["model"] as? String,
              name.hasPrefix("Bambu Lab ") else {return false}
        return name.dropFirst("Bambu Lab ".count).caseInsensitiveCompare(displayed) == .orderedSame
    }

    static func live(printer name:String) throws -> [[String:Any]] {
        let dir = fm.temporaryDirectory.appendingPathComponent("pandakit-spools-"+UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let directory = try DeviceFilaments.read([:],into:dir).3
        let matches = (directory["devices"] as? [[String:Any]] ?? []).filter {
            deviceNameMatches($0,displayed:name)
        }
        guard matches.count == 1 else { return [] }
        return slots(in:try DeviceFilaments.read(matches[0],into:dir).3)
    }

    static func slots(in report:[String:Any]) -> [[String:Any]] {
        guard let ams = report["ams"] as? [String:Any] else { return [] }
        let mask = UInt64(String(describing:ams["tray_exist_bits"] ?? ""),radix:16) ?? 0
        var rows = [[String:Any]]()
        func add(_ label:String,_ tray:[String:Any]) {
            guard let hex = tray["tray_color"] as? String, [6,8].contains(hex.count), hex.allSatisfy(\.isHexDigit),
                  let type = tray["tray_type"] as? String, !type.isEmpty else { return }
            var item = detail(id:tray["tray_info_idx"] as? String ?? "",color:"#"+hex.prefix(6).uppercased(),
                              name:tray["tray_sub_brands"] as? String ?? "",registered:tray["tray_color_name"],
                              colors:tray["cols"] as? [String] ?? [],product:tray["tray_id_name"] as? String)
            if item["name"] as? String == "" { item["name"] = type }
            item["tray"] = label
            if let level=Int(String(describing:tray["remain"] ?? "")), (0...100).contains(level) { item["remaining"]=level }
            rows.append(item)
        }
        for unit in ams["ams"] as? [[String:Any]] ?? [] {
            guard let uid=Int(String(describing:unit["id"] ?? "")) else { continue }
            let kind=(Int(String(describing:unit["info"] ?? "1"),radix:16) ?? -1) & 15
            for tray in unit["tray"] as? [[String:Any]] ?? [] {
                guard let sid=Int(String(describing:tray["id"] ?? "")) else {continue}
                let label:String, bit:Int
                switch (kind,uid,sid) {
                case (5,_,0..<4): label="Q\(sid+1)";bit=24+sid
                case (6...7,_,0..<9): label=String(sid+1);bit=(kind==6 ? 28 : 37)+sid
                case (0...3,0..<4,0..<4): label=String(UnicodeScalar(65+uid)!)+String(sid+1);bit=4*uid+sid
                case (_,128...135,0): label="HT-"+String(UnicodeScalar(65+uid-128)!);bit=16+uid-128
                default:continue
                }
                if mask & (UInt64(1)<<bit) != 0 { add(label,tray) }
            }
        }
        // Studio may label an external reel differently on different machines. Only join exact labels.
        let external=report["virtual"] as? [[String:Any]] ?? (report["virtual"] as? [String:Any]).map { [$0] } ?? []
        for (idx,tray) in external.enumerated() { add("Ext \(idx+1)",tray) }
        let counts=Dictionary(grouping:rows,by:{$0["tray"] as? String ?? ""})
        return rows.filter { counts[$0["tray"] as? String ?? ""]?.count == 1 }
    }
}

private extension Set {
    var only: Element? { count == 1 ? first : nil }
}
