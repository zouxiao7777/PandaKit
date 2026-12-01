import AppKit
import WebKit

private final class PickerMessages: NSObject, WKScriptMessageHandler {
    var choice: [String: Any]?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any], body["name"] as? String == "chooseTray" { choice = body }
    }
}

@main enum PrintPickerTests {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await verify(); exit(0) }
            catch { print(error); exit(1) }
        }
        app.run()
    }

    @MainActor static func verify() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let configuration = WKWebViewConfiguration()
        let messages = PickerMessages()
        configuration.userContentController.add(messages, name: "host")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 900, height: 620), configuration: configuration)
        let window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = web
        window.orderBack(nil)
        web.loadFileURL(folder.appendingPathComponent("index.html"), allowingReadAccessTo: folder)
        for _ in 0..<100 {
            if (try? await web.evaluateJavaScript("typeof pickerReady === 'function'")) as? Bool == true { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let result = try await web.evaluateJavaScript("""
          cards.set(1,{tray:'4'}); stamp={source:'live'};
          pickerReady({token,slot:1,options:[
            {tray:'2',row:40,material:'Sup.PLA',nozzle:'0.4 mm Standard',color:'#FBFBFB',enabled:false},
            {tray:'4',row:40,material:'PLA',nozzle:'0.4 mm Standard',color:'#F55A74',enabled:true},
            {tray:'6',row:180,material:'PLA',nozzle:'0.4 mm Standard',color:'#0B2989',enabled:true}]});
          const tiles=[...document.querySelectorAll('#options button')];
          by('picker').open && tiles.length===3 && by('options').children.length===2 &&
            tiles[0].disabled && tiles[0].innerText.includes('Sup.PLA') &&
            tiles[1].getAttribute('aria-pressed')==='true' &&
            tiles[2].innerText.includes('6') && tiles[2].innerText.includes('PLA') &&
            tiles[2].innerText.includes('0.4 mm Standard') &&
            getComputedStyle(tiles[2].querySelector('.option-reel')).backgroundColor==='rgb(11, 41, 137)'
          """)
        precondition(result as? Bool == true, "Studio options must show their slot, filament, nozzle and actual color")
        _ = try await web.evaluateJavaScript("tiles[0].click(); void 0")
        precondition(messages.choice == nil)
        _ = try await web.evaluateJavaScript("tiles[2].click(); void 0")
        for _ in 0..<20 where messages.choice == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(messages.choice?["slot"] as? Int == 1 && messages.choice?["tray"] as? String == "6")
        print("PASS visible Studio picker data, disabled slots, selected tray, and choosing an available spool in WebKit")
    }
}
