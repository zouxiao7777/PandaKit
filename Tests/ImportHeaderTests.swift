import AppKit
import WebKit

@MainActor private final class HeaderMessages: NSObject, WKScriptMessageHandler {
    var received: [[String: Any]] = []
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { received.append(body) }
    }
}

@main enum ImportHeaderTests {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await verify(); exit(0) }
            catch { print(error); exit(1) }
        }
        NSApp.run()
    }

    @MainActor static func verify() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let page = folder.appendingPathComponent("import.html")
        let config = WKWebViewConfiguration()
        let messages = HeaderMessages()
        config.userContentController.add(messages, name: "host")
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 650), configuration: config)
        let window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = web
        func load(object: Bool) async throws {
            messages.received.removeAll()
            var url = URLComponents(url: page, resolvingAgainstBaseURL: false)!
            url.queryItems = [.init(name: "entry", value: object ? "object" : "import")]
            web.loadFileURL(url.url!, allowingReadAccessTo: folder)
            for _ in 0..<100 {
                if messages.received.contains(where: { $0["action"] as? String == "ready" }) { return }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            throw NSError(domain: "Import header did not load", code: 1)
        }
        func check(_ js: String) async throws {
            let value = try await web.evaluateJavaScript(js)
            guard value as? Bool == true else { throw NSError(domain: "Import header: " + js, code: 1) }
        }
        try await load(object: false)
        try await check("""
            const path='/models/subfolder/彩色模型.STEP';
            const opened=[{id:'A',fileName:'Panda.3mf',name:'Panda',pid:41,path:'/a/Panda.3mf',saved:true},
                          {id:'B',fileName:'',name:'Untitled*',pid:72,path:'',saved:false}];
            receive({type:'reading',name:'彩色模型.STEP',path});
            receive({type:'projects',items:opened,targetID:'A',targetName:'Panda'});
            $('modelName').textContent==='彩色模型.STEP' && $('modelPath').title===path &&
            $('modelPath').textContent===path && $('open').textContent==='更换模型…' &&
            $('destination').options[0].text==='Panda.3mf · 已保存' &&
            $('destination').options[1].text==='未命名工程 · 未保存' &&
            !$('lang') && !$('current') && !$('destinationField').hidden
            """)
        try await check("""
            $('destination').value='B'; $('destination').dispatchEvent(new Event('change'));
            $('destination').value==='A'
            """)
        try await check("""
            receive({type:'projects',items:opened,targetID:'B',targetName:'Untitled'});
            receive({type:'language',en:true});
            $('destination').value==='B' && $('destination').selectedOptions[0].text==='Untitled project · Unsaved' &&
            $('open').textContent==='Change model…' && $('modelPath').textContent===path
            """)
        try await check("""
            finish('add'); $('open').click(); const oldNonce=nonce; step=2;
            receive({type:'reading',name:'彩色模型.STEP',path});
            step===1 && nonce>oldNonce && $('modelName').textContent==='彩色模型.STEP'
            """)
        try await check("""
            const box=id=>$(id).getBoundingClientRect();
            box('modelName').right<=box('open').left && box('open').right<box('destinationField').left
            """)
        window.setContentSize(NSSize(width: 490, height: 500))
        try await Task.sleep(nanoseconds: 100_000_000)
        try await check("""
            box('destinationField').top>=box('modelPath').bottom &&
            box('destination').right<=innerWidth && box('modelName').right<=box('open').left
            """)
        precondition(messages.received.contains { $0["action"] as? String == "destination" && $0["id"] as? String == "B" })
        precondition(messages.received.contains { $0["action"] as? String == "add" && $0["targetID"] as? String == "B" })
        precondition(messages.received.contains { $0["action"] as? String == "model" })
        window.setContentSize(NSSize(width: 1000, height: 650))
        try await load(object: true)
        try await check("""
            receive({type:'objectProject',name:'First.3mf',path:'/projects/First.3mf'});
            receive({type:'objects',objects:[{id:'1',name:'Cup'},{id:'2',name:'Base'}]});
            receive({type:'selection',ids:['1','2']});
            const rect=id=>$(id).getBoundingClientRect();
            $('modelName').textContent==='First.3mf' && $('open').textContent==='更换项目…' &&
            $('objectList').textContent==='Cup、Base' && $('objectPickerLabel').textContent==='当前所选对象' &&
            rect('modelName').right<=rect('open').left && rect('open').right<rect('objectPicker').left &&
            $('destinationField').hidden && !$('lang')
            """)
        try await check("""
            $('open').click();
            receive({type:'objectProject',name:'Second.3mf',path:'/other/Second.3mf'});
            $('modelName').textContent==='Second.3mf' && $('modelPath').textContent==='/other/Second.3mf' &&
            $('objectList').disabled && !$('objectList').textContent.includes('Cup')
            """)
        try await check("""
            receive({type:'objects',objects:[{id:'1',name:'Roof'}]});
            receive({type:'selection',ids:['1']}); receive({type:'language',en:true});
            finish('applyObject');
            $('open').textContent==='Change project…' && $('objectList').textContent==='Roof' &&
            $('objectProjectLabel').textContent==='Current project' && !$('objectList').disabled
            """)
        precondition(messages.received.contains { $0["action"] as? String == "open" })
        precondition(messages.received.contains { $0["action"] as? String == "applyObject" && $0["projectPath"] as? String == "/other/Second.3mf" })
        print("PASS import and object headers, model replacement, destination switching, project and object switching, save targets, layout and shared language")
    }
}
