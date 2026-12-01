import AppKit
import WebKit
import ScreenCaptureKit
import CryptoKit

final class LocalFiles:NSObject,WKURLSchemeHandler {
    let root:URL, web:URL
    init(root:URL,web:URL){self.root=root;self.web=web}
    func webView(_ webView:WKWebView,start task:WKURLSchemeTask){
        guard let url=task.request.url,url.host=="local" else{return}
        let parts=url.pathComponents.filter{$0 != "/"}
        var f:URL?
        if parts.count==1,["index.html","app.js", "preview-scroll.js","viewer.js","language.js","style.css","preview-modes.js","preview-modes.css","color-names.js","filament-details.js"].contains(parts[0]){f=web.appendingPathComponent(parts[0])}
        if parts.count==3,parts[0]=="work",UUID(uuidString:parts[1]) != nil,["paths.bin","plate.png"].contains(parts[2]){f=root.appendingPathComponent(parts[1]).appendingPathComponent(parts[2])}
        guard let file=f,let data=try? Data(contentsOf:file,options:.mappedIfSafe) else{task.didFailWithError(PreviewError("预览资源无法读取", "The preview resource could not be opened."));return}
        let type=["html":"text/html","js":"application/javascript","css":"text/css","png":"image/png","bin":"application/octet-stream"][file.pathExtension]!
        task.didReceive(HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:["Content-Type":type,"Access-Control-Allow-Origin":"*","Cache-Control":"no-cache"])!)
        task.didReceive(data);task.didFinish()
    }
    func webView(_ webView:WKWebView,stop task:WKURLSchemeTask){}
}
final class PrintCheckWindow:NSObject,WKScriptMessageHandler,NSWindowDelegate,WKNavigationDelegate {
    let root=fm.temporaryDirectory.appendingPathComponent("plate-preview-"+UUID().uuidString)
    var window:PandaKitWindow!,web:WKWebView!
    var live=[Input](),extra=[Input](),selected:Input?,token="",header:Header?,ready=false
    var pendingURL:URL?,pendingShot:URL?,exportURL:URL?,exportFocus = -1,lastScan=false,actualOnly=false
    var autoRead=true,lastImageHash:SHA256.Digest?,mapRequest=UUID()
    private var modeShortcut: PreviewModeShortcut?
    var watch:Timer?
    private var captureDenied = false
    private var editInProgress = false
    private var displayed = [[String:Any]]()
    private var liveWindowID: CGWindowID?
    private var printerName: String?
    private var printerQuery = UUID()
    private var lastPrinterRead = Date.distantPast
    private func readPrinterDetails(name:String?,force:Bool=false) {
        let changed = name != printerName
        if changed || force {
            printerName=name; printerQuery=UUID()
            call("printerDetails",["token":token,"reset":true,"slots":[]])
        }
        guard let name,changed || force || Date().timeIntervalSince(lastPrinterRead)>60 else {return}
        let key=UUID(), slice=token
        printerQuery=key;lastPrinterRead=Date()
        DispatchQueue.global(qos:.utility).async {
            let slots=(try? PrintFilamentDetails.live(printer:name)) ?? []
            DispatchQueue.main.async {
                guard self.token==slice,self.printerQuery==key else{return}
                self.call("printerDetails",["token":slice,"slots":slots])
            }
        }
    }
    private var currentTask = ""
    private var sliceDate: Date?
    private struct Change {
        let editor: PrintMappingEditor
        let base: PrintAssignment
        let choice: PrintSlotOption
    }
    private var drafts = [Int:Change]()
    private var pickerRequest: Int?
    private var offered: (Int, PrintMappingEditor, PrintAssignment, [PrintSlotOption])?
    func allowDiscard() -> Bool {
        guard !editInProgress else { return false }
        if drafts.isEmpty { return true }
        let alert = NSAlert()
        alert.messageText = UIString("放弃尚未保存的槽位更改？","Discard the unsaved slot changes?").value
        alert.addButton(withTitle:UIString("继续编辑","Keep editing").value)
        alert.addButton(withTitle:UIString("放弃更改","Discard changes").value)
        return alert.runModal() == .alertSecondButtonReturn
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { !editInProgress }
    private func sendEditState(_ message: UIString? = nil) {
        let changes = drafts.map { slot, change -> [String:Any] in
            change.choice.payload.merging(["slot":slot]) { _,new in new }
        }
        call("editState",["token":token,"drafts":changes,"message":message?.payload ?? [:]])
    }
    @MainActor private func pick(_ slot: Int, request: Int, key: String) async {
        guard key == token else { return }
        func fail(_ reason: UIString) {
            call("pickerFailed", ["token":key, "request":request, "message":reason.payload])
        }
        guard !editInProgress else { fail(UIString("上一次读取仍在进行，请稍后刷新。","The previous read is still in progress. Refresh again shortly.")); return }
        pickerRequest=request
        offered=nil
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
            fail(UIString("在「隐私与安全性 → 辅助功能」中允许 PandaKit 后，再点耗材卡。","Allow PandaKit in Privacy & Security → Accessibility, then click the card again."));return
        }
        guard let item=selected, let pid=item.pid, let id=liveWindowID, let h=header, let date=sliceDate,
              displayed.contains(where:{ $0["slot"] as? Int == slot }),
              let name=AXPrint.taskName(pid), !name.isEmpty, currentTask.isEmpty || name==currentTask else {
            fail(PrintMappingEditor.changed.message);return
        }
        let k=token
        let candidates=liveInputs().filter { $0.pid == pid }
        if candidates.count > 1 {
            let possible=candidates.filter { plate in
                guard let other=try? Header(plate.url),let w=other.grams,let target=h.grams else { return true }
                return other.slots==h.slots && other.colors==h.colors && abs(w-target)<0.15
            }
            guard possible.count==1,possible.first?.id==item.id else {
                fail(UIString("同一工程有无法区分的切片。请在 Studio 核对并更换这个任务的槽位。","Several plates in this project have indistinguishable slices. Change this job’s slots in Studio."));return
            }
        }
        let editor=PrintMappingEditor(pid:pid,windowID:id,header:h,slice:item.url,modified:date,taskName:name,
                                     isCurrent:{ [weak self] in self?.token==k && self?.liveWindowID==id })
        editInProgress=true;mapRequest=UUID()
        defer { editInProgress=false }
        do {
            let (cards,options) = try await editor.openPicker(slot:slot)
            guard token==k, pickerRequest==request, let card=cards.first(where:{$0["slot"] as? Int==slot}) else {return}
            displayed=cards
            offered=(slot,editor,PrintAssignment(card),options)
            presentWindow()
            call("mapped",["token":k,"cards":cards,"stamp":["source":"live","date":self.date(Date())]])
            call("pickerReady",["token":k,"request":request,"slot":slot,"options":options.map(\.payload)])
        } catch {
            if token==k && pickerRequest==request {presentWindow();fail(UIString(error:error))}
        }
    }
    private func choose(slot: Int, tray: String) {
        guard let (source,editor,base,options)=offered,source==slot,
              let choice=options.first(where:{$0.tray==tray && $0.enabled}) else {sendEditState();return}
        if choice.tray==base.tray { drafts.removeValue(forKey:slot) }
        else { drafts[slot]=Change(editor:editor,base:base,choice:choice) }
        offered=nil; pickerRequest=nil; sendEditState()
    }
    @MainActor private func commit() async {
        guard !editInProgress else {return}
        let k=token
        guard let pid=selected?.pid, let id=liveWindowID else {sendEditState(PrintMappingEditor.changed.message);return}
        editInProgress=true;offered=nil;mapRequest=UUID()
        var saved=0
        do {
            for slot in drafts.keys.sorted() {
                guard let change=drafts[slot] else {continue}
                let cards=try await change.editor.apply(slot:slot,base:change.base,choice:change.choice)
                guard k==token else {break}
                displayed=cards;drafts.removeValue(forKey:slot);saved+=1
                call("mapped",["token":k,"cards":cards,"stamp":["source":"live","date":date(Date())]])
            }
            editInProgress=false
            guard k==token else{return}
            sendEditState(UIString("Studio 中的耗材匹配已核对。","Filament assignments verified in Studio."))
            window.performClose(nil)
            if StudioWindow.visible(for:pid)?.id == id { NSRunningApplication(processIdentifier:pid)?.activate(options:[]) }
        } catch {
            editInProgress=false
            guard token==k else{return}
            let reason=UIString(error:error)
            presentWindow()
            sendEditState(saved==0 ? reason : UIString("已更新 \(saved) 张耗材卡。","Updated \(saved) filament cards.").appending(reason,separator:" "))
        }
        lastImageHash=nil
    }
    private var sliceRendered = false
    private let permissionHint = UIString("macOS 拒绝了 PandaKit 的录屏请求。在系统设置中允许当前安装的 PandaKit，按系统提示重新打开，再点「读取耗材」。", "macOS denied screen recording for PandaKit. Allow the installed app in System Settings, reopen it if requested, then click Read filaments.")
    private let waitingForJob = UIString("正在显示项目配色。在这个工程点「打印单盘」打开「发送打印任务」，槽位会自动更新。", "Showing project colors. Open Print Plate in this project. Its AMS assignments will appear automatically.")
    var pendingStudio:pid_t?
    var onClose:(() -> Void)?
    var all:[Input]{extra+live}
    func call(_ fn:String,_ data:Any){
        guard let b=try? JSONSerialization.data(withJSONObject:data,options:[.fragmentsAllowed]),let json=String(data:b,encoding:.utf8) else{return}
        web.evaluateJavaScript("void window.\(fn)(\(json))"){_,e in if let e=e{fputs(e.localizedDescription+"\n",stderr)}}
    }
    var exportFinished: ((String?) -> Void)?
    func exportError(_ reason:String){
        guard exportURL != nil else{return}
        exportFinished?(reason)
    }
    func notice(_ text:UIString){ call("notice",text.payload) }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if url.scheme == "plate", url.host == "local" { decisionHandler(.allow); return }
        if action.navigationType == .linkActivated, url.scheme == "https", url.host == "github.com" {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }
    func updateNativeLanguage() {
        window.title = "PandaKit · " + UIString("打印配色核对", "Print Color Check").value
    }
    func refreshLanguage() {
        guard window != nil else { return }
        updateNativeLanguage()
        if ready { call("setLanguage",InterfaceLanguage.current.rawValue) }
    }
    func show(studio:pid_t?, arguments:[String] = []) {
        pendingStudio=studio
        if window != nil {
            if ready && !editInProgress && (drafts.isEmpty || selected?.pid != studio && allowDiscard()) { openStudio(studio) }
            presentWindow()
            return
        }
        try? fm.createDirectory(at:root,withIntermediateDirectories:true)
        let config=WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFiles(root:root,web:Bundle.main.resourceURL!.appendingPathComponent("PrintCheck")),forURLScheme:"plate")
        let startup = "window.initialLanguage = '\(InterfaceLanguage.current.rawValue)';"
        config.userContentController.addUserScript(WKUserScript(source:startup,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        config.userContentController.add(self,name:"host")
        web=WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate=self
        window=PandaKitWindow(size: NSSize(width: 1050, height: 810), minimum: NSSize(width: 440, height: 340))
        window.configurePreviewScroll(web)
        modeShortcut = PreviewModeShortcut(window:window,web:web)
        window.contentView=web;window.delegate=self;window.positionOnOpen(maximized: false)
        updateNativeLanguage()
        let args=arguments
        if args.contains("--export"), args.last == "--export" { exportFinished?("Missing export destination."); return }
        if let i=args.firstIndex(of:"--export"),i+1<args.count{exportURL=URL(fileURLWithPath:args[i+1])}
        actualOnly=args.contains("--actual-only")
        if let i=args.firstIndex(of:"--highlight"),i+1<args.count{exportFocus=(Int(args[i+1]) ?? 0)-1}
        if let i=args.firstIndex(of:"--snapshot"),i+1<args.count{pendingShot=URL(fileURLWithPath:args[i+1])}
        if let i=args.firstIndex(of:"--project"),i+1<args.count{pendingURL=URL(fileURLWithPath:args[i+1])}
        watch=Timer.scheduledTimer(withTimeInterval:4,repeats:true){[weak self] _ in
            guard let self=self,self.autoRead,!self.editInProgress,self.pickerRequest == nil,self.drafts.isEmpty,self.exportURL==nil,self.sliceRendered,self.selected?.pid != nil,!self.captureDenied else{return}
            Task{@MainActor in self.capture(quiet:true)}
        }
        web.load(URLRequest(url:URL(string:"plate://local/index.html")!))
        presentWindow()
    }
    private func presentWindow() {
        NSApp.unhide(nil)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func windowWillClose(_ notification:Notification) {
        shutdown()
        exportFinished?("Export window closed.")
        onClose?()
    }
    func shutdown() {
        modeShortcut=nil
        watch?.invalidate()
        sliceRendered=false
        autoRead=false
        token=UUID().uuidString
        mapRequest=UUID()
        web?.configuration.userContentController.removeScriptMessageHandler(forName:"host")
        try? fm.removeItem(at:root)
    }
    private func pendingPrintInputs() -> [Input] {
        let candidates=liveInputs()
        let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]] ?? []
        let visible=Set(windows.compactMap { entry -> pid_t? in
            guard PrintTaskWindow.isTaskTitle(entry[kCGWindowName as String] as? String ?? "") else{return nil}
            return entry[kCGWindowOwnerPID as String] as? pid_t
        })
        let grouped=Dictionary(grouping:candidates,by:{$0.pid})
        return grouped.flatMap { pid,plates -> [Input] in
            guard let pid else{return []}
            let task=PrintTaskWindow.visible(in:pid)
            guard task != nil || visible.contains(pid) else{return []}
            guard let grams=task?.grams,plates.count>1 else{return plates}
            return plates.filter { plate in
                guard let h=try? Header(plate.url),let weight=h.grams else{return false}
                return abs(grams-weight)<=0.025+Double(h.slots.count)*0.005
            }
        }.sorted {mtime($0.url)>mtime($1.url)}
    }
    func openStudio(_ pid:pid_t?) {
        live=pendingPrintInputs()
        guard let pid else { refresh(keep:true);return }
        let plates = live.filter { $0.pid == pid }
        var current = plates.first
        if plates.count > 1, let grams = PrintTaskWindow.visible(in: pid)?.grams {
            let matches = plates.filter { plate in
                guard let header = try? Header(plate.url), let weight = header.grams else { return false }
                return abs(grams - weight) <= 0.025 + Double(header.slots.count) * 0.005
            }
            if matches.count == 1 { current = matches[0] }
        }
        if let item=current { list(item.id);load(item) }
        else {
            drafts.removeAll();offered=nil;pickerRequest=nil;displayed=[];liveWindowID=nil;selected=nil; sliceRendered=false; header=nil; token=UUID().uuidString; mapRequest=UUID()
            list(""); call("loading",token);call("loaded",["token":token,"error":UIString("在 Studio 完成切片并打开「发送打印任务」窗口，然后点刷新。","Slice the plate, open its Send Print Job window in Studio, then click Refresh.").payload])
        }
    }
    func list(_ id:String){call("setSources",["list":all.map{["id":$0.id,"label":$0.label.payload]},"id":id])}
    func refresh(keep:Bool){
        live=pendingPrintInputs()
        let next=(keep ? all.first{$0.id==selected?.id}:nil) ?? live.first{$0.pid==pendingStudio} ?? all.first
        list(next?.id ?? "")
        if let next=next{load(next)}else{selected=nil;sliceRendered=false;header=nil;token=UUID().uuidString;call("loading",token);call("loaded",["token":token])}
    }
    func openFile(_ u:URL){
        let same=live.filter{$0.origin?.standardizedFileURL==u.standardizedFileURL}
        if same.count==1 {list(same[0].id);load(same[0]);return}
        do{let added=try imported(u);extra.removeAll{$0.url==u};extra=added+extra;list(added[0].id);load(added[0])}catch{notice(UIString(error:error))}
    }
    func date(_ d:Date)->String{let f=DateFormatter();f.dateFormat="MM-dd HH:mm:ss";return f.string(from:d)}
    func load(_ item:Input){
        sliceRendered=false;printerName=nil;printerQuery=UUID()
        let previous=token
        drafts.removeAll();offered=nil;pickerRequest=nil;displayed=[];liveWindowID=nil;currentTask="";sliceDate=mtime(item.url)
        captureDenied=false;lastImageHash=nil;autoRead=true;mapRequest=UUID();selected=item;token=UUID().uuidString;header=nil;let k=token
        let dir=root.appendingPathComponent(k),base="plate://local/work/"+k+"/"
        call("loading",k)
        let helper=Bundle.main.url(forAuxiliaryExecutable:"plate-paths")!
        DispatchQueue.global(qos:.userInitiated).async{
            var data:[String:Any]=["token":k,"detail":item.label.payload];var h:Header?
            do{
                try fm.createDirectory(at:dir,withIntermediateDirectories:true)
                let img=dir.appendingPathComponent("plate.png")
                if let p=item.image, (try? fm.copyItem(at:p,to:img)) != nil{data["plate"]=base+"plate.png"}
                if let member=item.imageMember{_ = try run("/usr/bin/unzip",["-p",item.url.path,member],to:img);data["plate"]=base+"plate.png"}
                var u=item.url
                if let member=item.member{u=dir.appendingPathComponent("plate.gcode");_ = try run("/usr/bin/unzip",["-p",item.url.path,member],to:u)}
                guard u.pathExtension=="gcode" else{throw PreviewError("此工程没有已切片路径。在 Studio 切片后刷新，或打开导出的 .gcode.3mf。", "This project has no sliced toolpaths. Slice it in Studio and refresh, or open an exported .gcode.3mf.")}
                let before=mtime(u);h=try Header(u)
                _ = try run(helper.path,[u.path,dir.appendingPathComponent("paths.bin").path])
                guard before==mtime(u) else{throw PreviewError("切片正在更新，请完成后刷新。", "The slice is being updated. Refresh once slicing is complete.")}
                data["materials"]=PrintFilamentDetails.project(h!)
                data["paths"]=base+"paths.bin";data["types"]=h!.types;data["colors"]=h!.colors;data["detail"]=item.label.appending(h!.detail,separator:"  ·  ").payload
            }catch{data["error"]=UIString(error:error).payload}
            DispatchQueue.main.async{
                guard self.token==k else{try? fm.removeItem(at:dir);return}
                self.header=h;self.call("loaded",data)
                if !previous.isEmpty{try? fm.removeItem(at:self.root.appendingPathComponent(previous))}
            }
        }
    }
    func mapImage(_ u:URL,source:String,date:String, windowID:CGWindowID?=nil, taskName:String=""){
        guard let h=header else{notice(UIString("请先选择已完成切片的工程。", "Select a completed slice first."));return}
        let k=token,request=UUID();mapRequest=request;call("mapPending",UIString("正在核对耗材卡…", "Checking filament cards…").payload)
        DispatchQueue.global(qos:.userInitiated).async{
            do{
                defer{if u.deletingLastPathComponent()==self.root,u.lastPathComponent.hasPrefix("window-"){try? fm.removeItem(at:u)}}
                let reader=try MappingReader(u)
                let cards=try reader.read(colors:h.colors,slots:h.slots,grams:h.grams)
                let printer = windowID == nil ? nil : reader.selectedPrinterName()
                DispatchQueue.main.async {
                    guard k == self.token, self.mapRequest == request else { return }
                    self.displayed=cards;self.liveWindowID=windowID;self.currentTask=taskName
                    self.readPrinterDetails(name:printer)
                    self.call("mapped", ["token":k, "cards":cards, "stamp":["source":source,"date":date]])
                    guard self.exportURL != nil else { return }
                    if cards.contains(where: { $0["tray"] == nil }) {
                        self.exportError(UIString("此盘还有耗材缺少已确认的槽位。","Some filaments on this plate still lack a verified assignment.").value)
                    } else {
                        self.call("saveImage",["focus":self.exportFocus,"single":self.actualOnly])
                    }
                }
            }catch{DispatchQueue.main.async{if k==self.token && self.mapRequest==request{self.lastImageHash=nil;self.call("mapFailed",UIString(error:error).payload);self.exportError(error.localizedDescription)}}}
        }
    }
    @MainActor func capture(quiet:Bool=false){
        guard let pid=selected?.pid else{notice(UIString("请选择运行中工程的切片，并打开该盘的发送窗口。", "Select a slice from a running Studio project and open its send dialog."));return}
        guard !editInProgress,!lastScan else{return};lastScan=true
        let k=token
        if !quiet{lastPrinterRead = .distantPast;captureDenied=false;lastImageHash=nil;call("mapPending",UIString("正在读取 Bambu Studio 发送窗口…", "Reading the Bambu Studio print window…").payload)}
        Task{
            defer{lastScan=false}
            do{
                // Ask ScreenCaptureKit directly. A legacy CoreGraphics preflight can be
                // negative even when ScreenCaptureKit can read the authorized window.
                let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:false)
                guard k==token && autoRead && !editInProgress && pickerRequest==nil else { return }
                NotificationCenter.default.post(name:.pandaKitRecordingAccess,object:true)
                let owned = content.windows.filter { $0.owningApplication?.processID == pid }
                var windows = owned.filter { $0.isOnScreen && PrintTaskWindow.isTaskTitle($0.title ?? "") }
                if windows.isEmpty, let task = PrintTaskWindow.visible(in: pid) {
                    windows = owned.filter {
                        let title = $0.title ?? ""
                        return (title.isEmpty || PrintTaskWindow.isTaskTitle(title)) && task.matches($0.frame)
                    }
                }
                guard windows.count == 1 else {
                    let message = windows.isEmpty ? waitingForJob : UIString("此工程有多个发送窗口。请保留要核对的任务后重试。","This project has multiple print windows. Keep the one to check open and retry.")
                    lastImageHash=nil;mapRequest=UUID()
                    call("mapFailed",message.payload)
                    exportError(message.value)
                    return
                }
                let name=AXPrint.taskName(pid) ?? ""
                let im=try await PrintMappingEditor.screenshot(windows[0])
                guard k==token && autoRead && !editInProgress && pickerRequest==nil else{return}
                guard let bytes=NSBitmapImageRep(cgImage:im).representation(using:.png,properties:[:]) else{throw PreviewError("未取得窗口图像", "The window image could not be captured.")}
                let digest=SHA256.hash(data:bytes)
                if lastImageHash==digest{return};lastImageHash=digest
                let f=root.appendingPathComponent("window-"+UUID().uuidString+".png")
                try bytes.write(to:f);mapImage(f,source:"live",date:date(Date()),windowID:windows[0].windowID,taskName:name)
            } catch {
                guard k==token && autoRead && !editInProgress && pickerRequest==nil else { return }
                mapRequest=UUID();lastImageHash=nil
                let e = error as NSError
                if e.domain == SCStreamErrorDomain && e.code == SCStreamError.Code.userDeclined.rawValue {
                    NotificationCenter.default.post(name:.pandaKitRecordingAccess,object:false)
                    captureDenied = true
                    call("captureDenied",permissionHint.payload)
                    exportError(permissionHint.value)
                } else {
                    call("mapFailed",UIString(error:error).payload)
                    exportError(error.localizedDescription)
                }
            }
        }
    }
    func save(_ b:[String:Any]){
        guard let s=b["png"] as? String,let bytes=Data(base64Encoded:s),bytes.prefix(4)==Data([137,80,78,71]) else{return}
        if let u=exportURL{do{try bytes.write(to:u,options:.withoutOverwriting);print(u.path)}catch{exportError(error.localizedDescription);return};exportFinished?(nil);return}

    }
    func userContentController(_ c:WKUserContentController,didReceive message:WKScriptMessage){
        guard let b=message.body as? [String:Any],let name=b["name"] as? String else{return}
        if exportURL != nil {fputs(name+"\n",stderr)}
        switch name{
        case "ready":ready=true;refreshLanguage();if let u=pendingURL{pendingURL=nil;live=pendingPrintInputs();openFile(u)}else{openStudio(pendingStudio)}
        case "failed":exportError(b["error"] as? String ?? UIString("无法载入","Could not load preview.").value)
        case "rendered":
            guard b["token"] as? String==token else{return}
            if let u=pendingShot{pendingShot=nil;autoRead=false;mapImage(u,source:"supplied",date:date(mtime(u)))}
            else if selected?.pid != nil {sliceRendered=true; Task{@MainActor in capture(quiet:true)}}
            else {exportError(UIString("此文件没有实时任务窗口，请提供 --snapshot 发送窗口截图。","This file has no live print window. Supply a screenshot with --snapshot.").value)}
        case "refresh":if allowDiscard(){refresh(keep:true)}
        case "picker":
            if let key=b["token"] as? String, let slot=b["slot"] as? Int, let request=b["request"] as? Int {
                Task{@MainActor in await pick(slot,request:request,key:key)}
            }
        case "chooseTray":
            if b["token"] as? String==token, let request=b["request"] as? Int, request==pickerRequest,
               let slot=b["slot"] as? Int, let tray=b["tray"] as? String {choose(slot:slot,tray:tray)}
        case "pickerClosed":
            if b["token"] as? String==token, b["request"] as? Int==pickerRequest {offered=nil;pickerRequest=nil}
        case "closeWithoutSaving":
            guard b["token"] as? String == token, !editInProgress else { return }
            drafts.removeAll()
            window.performClose(nil)
        case "commit":if b["token"] as? String==token {Task{@MainActor in await commit()}}
        case "ams":
            autoRead=true
            Task{@MainActor in capture()}
        case "screenSettings":
            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {NSWorkspace.shared.open(url)}
        case "select":if allowDiscard(),let id=b["id"] as? String,let input=all.first(where:{$0.id==id}){load(input)}
        case "fullscreen":window.toggleFullScreen(nil)
        case "save":save(b)
        default:break
        }
    }
}
