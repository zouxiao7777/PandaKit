import AppKit
import WebKit

private final class PickerMessages: NSObject, WKScriptMessageHandler {
    var choice: [String: Any]?
    var requests = [Int]()
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String:Any] else { return }
        if body["name"] as? String == "chooseTray" { choice=body }
        if body["name"] as? String == "picker", let request=body["request"] as? Int { requests.append(request) }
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
          cards.set(1,{tray:'4', color:'#F55A74'}); cards.set(2,{unreadable:true}); stamp={source:'live'};
          pathOK=true;original=['#FFF','#F55A74','#000000'];show();openPicker(1);
          const choices=[
            {tray:'2',row:40,material:'Sup.PLA',nozzle:'0.4 mm Standard',color:'#FBFBFB',enabled:false},
            {tray:'4',row:40,material:'PLA',nozzle:'0.4 mm Standard',color:'#F55A74',enabled:true},
            {tray:'6',row:180,material:'PLA',nozzle:'0.4 mm Standard',color:'#0B2989',enabled:true}];
          pickerReady({token,request:picker.request,slot:1,options:choices});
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
        func check(_ script: String, _ explanation: String) async throws {
            let result=try await web.evaluateJavaScript(script)
            precondition(result as? Bool == true, explanation)
        }
        try await check("tiles[2].click(); by('picker').open && !by('pickerConfirm').disabled", "A click only selects a spool")
        precondition(messages.choice == nil)
        try await check("by('pickerClose').click(); !by('picker').open && assignment(1).tray==='4'", "Close must discard a tentative change")
        try await check("""
            openPicker(1);pickerReady({token,request:picker.request,slot:1,options:choices});
            by('options').querySelectorAll('button')[2].click();const previousRequest=picker.request;
            by('pickerRefresh').click();pickerReady({token,request:previousRequest,slot:1,options:choices});
            by('pickerConfirm').disabled && !by('options').childElementCount
            ""","Refresh must request new options and ignore stale responses")
        try await check("""
            pickerFailed({token,request:picker.request,message:{zh:'请刷新',en:'Please refresh'}});
            !by('pickerRefresh').disabled && by('pickerStatus').textContent==='请刷新' && by('pickerConfirm').disabled
            ""","A failed read is actionable inside the picker")
        try await check("""
            by('pickerRefresh').click();
            pickerReady({token,request:picker.request,slot:1,options:choices.map(o=>o.tray==='6'?{...o,color:'#112233'}:o)});
            by('pickerConfirm').disabled && by('pickerStatus').textContent.includes('变化')
            ""","Replacing a spool invalidates its previous selection")
        try await check("""
            setLanguage('en');
            !by('aboutButton') && !by('language') && !by('open') && by('capture').textContent==='Read filaments'
            && by('pickerConfirm').textContent==='Confirm' && by('options').innerText.includes('Slot 6')
            && by('swatches').querySelector('.slot-warning').title.includes('manually')
            && by('swatches').querySelector('.spool').style.getPropertyValue('--filament')==='#F55A74'
            ""","Print check and its open popup follow the shared language")
        try await check("""
            by('options').querySelectorAll('button')[2].click();by('pickerConfirm').click();!by('picker').open
            ""","Confirm accepts the selected spool")
        for _ in 0..<30 where messages.choice == nil { try await Task.sleep(nanoseconds:10_000_000) }
        precondition(messages.choice?["slot"] as? Int == 1 && messages.choice?["tray"] as? String == "6")
        precondition(messages.requests.count==4 && Set(messages.requests).count==4)
        try await check("""
            const rect=by('gl').getBoundingClientRect();
            const mod=(held,standalone,time)=>window.pandaKitPreviewModifier({held,standalone,time,x:rect.x+100,y:rect.y+80});
            mod(true,true,10);mod(false,true,105);
            mode==='inspect' && by('pickMode').getAttribute('aria-pressed')==='true'
            && by('pickShortcut').textContent.includes('⌘') && by('previewModes').parentNode===by('stage')
            ""","A quick Command tap toggles the shared overlay")
        try await check("""
            mod(true,true,200);mod(true,false,230);mod(false,true,280);
            mod(true,true,500);mod(false,true,1000);
            openPicker(2);mod(true,true,1200);mod(false,true,1250);
            by('picker').dispatchEvent(new Event('cancel',{cancelable:true}));
            mode==='inspect' && !by('picker').open
            ""","Chords, long presses and editing a modal must not toggle the preview mode")
        web.frame.size=NSSize(width:460,height:270)
        try await check("""
            openPicker(2);pickerReady({token,slot:2,request:picker.request,options:choices});
            const body=by('options'), footer=by('pickerConfirm').getBoundingClientRect();
            footer.bottom<=innerHeight && body.scrollHeight>=body.clientHeight && by('pickerRefresh').getBoundingClientRect().left<footer.left
            ""","The compact picker keeps refresh and confirm visible")
        print("PASS WebKit two-phase selection, cancel, real refresh requests, stale results, error recovery, language, compact footer, spool warnings, and mode keyboard controls")
    }
}
