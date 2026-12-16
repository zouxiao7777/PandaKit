import AppKit
import WebKit

private final class PickerMessages: NSObject, WKScriptMessageHandler {
    var choice: [String: Any]?
    var requests = [Int]()
    var actions = [String]()
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String:Any] else { return }
        if let name=body["name"] as? String { actions.append(name) }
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
          if(by('sources').title || !by('refresh').title.includes('发送打印任务') || by('sources').labels[0].textContent!=='待打印任务')throw Error('Pending job toolbar');
          pathOK=true;original=['#FFFFFF','#F55A74','#000000'];show();
          by('swatches').querySelector('[data-slot="2"]').click();
          if(selection!==2 || viewer.selected!==2 || by('allColors').hidden || by('picker').open)throw Error('Filter clicked a picker');
          const angle=viewer.az;by('allColors').click();
          if(selection!==-1 || !by('allColors').hidden || viewer.az!==angle)throw Error('Clear reset the camera');
          by('swatches').querySelector('[data-slot="2"]').click();
          by('swatches').querySelector('[data-edit="1"]').click();
          if(selection!==2)throw Error('Editing changed the preview filter');
          const choices=[
            {tray:'2',row:40,material:'Sup.PLA',nozzle:'0.4 mm Standard',color:'#FBFBFB',enabled:false},
            {tray:'4',row:40,material:'PLA',nozzle:'0.4 mm Standard',color:'#F55A74',enabled:true},
            {tray:'6',row:180,material:'PLA',nozzle:'0.4 mm Standard',color:'#0B2989',enabled:true,
             reelImage:'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6nXAAAAAASUVORK5CYII='}];
          pickerReady({token,request:picker.request,slot:1,options:choices});
          const tiles=[...document.querySelectorAll('#options button')];
          by('picker').open && tiles.length===3 && by('options').children.length===2 &&
            tiles[0].disabled && tiles[0].innerText.includes('Sup.PLA') &&
            tiles[1].getAttribute('aria-pressed')==='true' &&
            tiles[2].innerText.includes('6') && tiles[2].innerText.includes('PLA') &&
            tiles[2].innerText.includes('0.4 mm Standard') &&
            tiles[2].querySelector('img.option-reel')?.src.endsWith(choices[2].reelImage) && tiles[0].innerText.includes('余量未知')
          """)
        precondition(result as? Bool == true, "Studio options must show their slot, filament, nozzle and actual color")
        _ = try await web.evaluateJavaScript("tiles[0].click(); void 0")
        precondition(messages.choice == nil)
        func check(_ script: String, _ explanation: String) async throws {
            let result=try await web.evaluateJavaScript(script)
            precondition(result as? Bool == true, explanation)
        }
        try await check("""
            printerDetails({token,slots:[{tray:'4',name:'Bambu PLA Basic',color:'#F55A74',colorName:{zh:'樱花粉',en:'Cherry pink'},remaining:0}]});
            tiles[1].dispatchEvent(new MouseEvent('pointerover',{bubbles:true}));
            detailPanel.parentNode===by('picker') && detailPanel.innerText.includes('Bambu PLA Basic') &&
            detailPanel.innerText.includes('0%') && detailPanel.innerText.includes('0.4 mm Standard') &&
            detailPanel.innerText.includes('樱花粉') && detailPanel.innerText.includes('#F55A74') && detailPanel.querySelector('.detail-swatch')
            !== null
            ""","A picker hover shows actual spool data, including zero remaining, inside the modal")
        try await check("""
            tiles[0].parentNode.dispatchEvent(new MouseEvent('pointerover',{bubbles:true}));
            detailPanel.innerText.includes('Sup.PLA') && detailPanel.innerText.includes('余量未知')
            ""","Unavailable choices still expose details")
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
            const tab = (mods={})=>document.activeElement.dispatchEvent(new KeyboardEvent('keydown',
                {key:'Tab',bubbles:true,cancelable:true,...mods}));
            by('gl').focus();
            !tab() && mode==='inspect' && by('pickMode').getAttribute('aria-pressed')==='true'
            && getComputedStyle(by('gl')).cursor==='default'
            && by('pickShortcut').textContent.includes('Tab') && by('stage').contains(by('previewModes'))
            ""","Tab on the preview toggles inspect mode")
        try await check("""
            const peer=by('peerCursor');
            function pointsToPeer(x,y){
                const r=stage.getBoundingClientRect();
                by('gl').dispatchEvent(new PointerEvent('pointermove',{bubbles:true,pointerType:'mouse',
                    clientX:r.left+r.width*x,clientY:r.top+r.height*y}));
                const p=peer.getBoundingClientRect();
                return !peer.hidden && Math.abs(p.left+p.width/2-(r.left+r.width*(x<.5?x+.5:x-.5)))<=1 &&
                    Math.abs(p.top+p.height/2-(r.top+r.height*y))<=1;
            }
            const fromLeft=pointsToPeer(.25,.4);
            const marker=by('gl').nextElementSibling;
            const customPointer=marker.classList.contains('previewPointer') && getComputedStyle(by('gl')).cursor==='none'
              && getComputedStyle(marker,'::before').backgroundColor!==getComputedStyle(peer).backgroundColor;
            setMode('browse');
            const fromRight=pointsToPeer(.75,.6);
            stage.dispatchEvent(new PointerEvent('pointerleave'));
            const leftStage=peer.hidden;
            pointsToPeer(.3,.3);by('full').dispatchEvent(new PointerEvent('pointermove',{bubbles:true}));
            const overControls=peer.hidden;
            setMode('inspect');
            customPointer && fromLeft && fromRight && leftStage && overControls && getComputedStyle(peer).pointerEvents==='none'
            ""","The other pane mirrors the primary dot in either direction and clears it over controls or outside the preview")
        try await check("""
            by('gl').focus();
            const chords=[{shiftKey:true},{ctrlKey:true},{metaKey:true},{altKey:true},{isComposing:true}];
            const pass=chords.every(mods=>tab(mods)) && !tab({repeat:true}) && mode==='inspect';
            by('sources').focus();
            const sourceTab=tab();
            openPicker(2);
            const modalTab=tab();
            by('picker').dispatchEvent(new Event('cancel',{cancelable:true}));
            pass && sourceTab && modalTab && mode==='inspect' && !by('picker').open
            ""","Modified Tab, repeats, form focus and the modal preserve the preview mode")
        try await check("""
            by('swatches').querySelector('[data-slot="2"]').click();
            const filtered=selection===2 && !by('allColors').hidden;
            by('swatches').querySelector('[data-slot="2"]').click();
            filtered && selection===-1 && by('allColors').hidden
            ""","A second click on the same swatch clears its preview filter")
        web.frame.size=NSSize(width:460,height:270)
        try await check("""
            openPicker(2);pickerReady({token,slot:2,request:picker.request,options:choices});
            const body=by('options'), footer=by('pickerConfirm').getBoundingClientRect();
            footer.bottom<=innerHeight && body.scrollHeight>=body.clientHeight && by('pickerRefresh').getBoundingClientRect().left<footer.left
            ""","The compact picker keeps refresh and confirm visible")
        try await check("""
            finishPicker(false);setLanguage('zh');original[4]='#FFE900';original[5]='#000000';
            cards.set(4,{tray:'9',color:'#FFFFFF'});cards.set(5,{tray:'6',color:'#0B2989'});show();
            const differences=by('swatches').querySelectorAll('.color-difference');
            const report=by('status').querySelector('.difference-summary').textContent;
            differences.length===2 && differences[0].closest('button').innerText.includes('槽 9') &&
            report.includes('槽 9、槽 6') && report.includes('项目配色与所选耗材配色') && !report.includes('耗材 5')
            ""","The summary identifies the same physical slots as the marked cards")
        try await check("""
            editState({token,drafts:[{slot:4,tray:'3',color:'#FFE900'}]});
            by('swatches').querySelectorAll('.color-difference').length===1 && !by('status').textContent.includes('槽 9') &&
            by('save').textContent==='保存' && by('close').textContent==='关闭' && !by('saveClose')
            ""","Drafts immediately update the difference badge and summary")
        try await check("by('close').click();by('save').click();by('close').disabled && by('save').disabled","Saving locks both buttons")
        for _ in 0..<30 where !messages.actions.contains("commit") { try await Task.sleep(nanoseconds:10_000_000) }
        precondition(messages.actions.suffix(2).elementsEqual(["closeWithoutSaving","commit"]))
        print("PASS WebKit two-phase selection, cancel, real refresh requests, stale results, error recovery, language, compact footer, spool warnings, and mode keyboard controls")
    }
}
