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
            $('destination').options[1].text==='未命名项目 · 未保存' &&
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
        // Two coplanar faces lead to a tinted face across a right-angle fold.
        let behavior = try await web.callAsyncJavaScript("""
            const buffers = {
              vertices: new Float32Array([0,0,0,1,0,0,0,1,0,1,1,0,1,0,1]),
              faces:new Uint32Array([0,1,2,2,1,3,3,1,4]),
              rgb:new Uint8Array([255,0,0,255,0,0,235,0,0]), labels:new Uint8Array([0,0,0]),
              adjacent:new Int32Array([-1,1,-1,0,2,-1,1,-1,-1]), area:new Float32Array([1/3,1/3,1/3])
            };
            read=async (_,name)=>buffers[name].buffer;
            await receive({type:'reading',name:'test.obj'});
            await receive({type:'mesh',id:'m',info:{bounds:[0,0,0,1,1,1],height:1,modelObjects:[]}});
            const grouped=async (id,smooth)=>receive({type:'groups',mesh:'m',id,
              items:[{hex:'#FF0000',ratio:1,faces:3}],stats:{source:2,colors:1,smooth,gap:0}});
            await grouped('g1',5);
            const test=(ok,message)=>{if(!ok)throw Error(message)};
            test(!!selection && !!stage && $('regroup').disabled && $('cancelParams').hidden, 'initial apply');
            const change=(id,value)=>{ $(id).value=value; $(id).oninput() };
            change('smooth',6); test(!$('regroup').disabled && $('regroup').classList.contains('primary'),'dirty');
            change('smooth',5); test($('regroup').disabled && $('cancelParams').hidden,'return to baseline');
            change('count',8); change('gap',1); $('auto').checked=true; $('auto').oninput();
            $('cancelParams').click(); test($('count').value==='4' && $('countRange').value==='4' &&
              $('gap').value==='0' && !$('auto').checked && $('cancelParams').hidden,'cancel all fields');
            $('pickMode').click(); $('pickScope').value='local'; $('pickScope').onchange();
            const tab=(target,opts={})=>target.dispatchEvent(new KeyboardEvent('keydown',{
              key:'Tab',bubbles:true,cancelable:true,...opts
            }));
            canvas.focus();
            test($('pickShortcut').textContent.includes('Tab') && !tab(canvas) && !picking,'Tab switches to browse');
            test(!tab(canvas,{repeat:true}) && !picking,'held Tab only switches once');
            test(tab(canvas,{shiftKey:true}) && !picking,'Shift-Tab can navigate');
            $('count').focus(); test(tab($('count')) && !picking,'Tab in a form field navigates');
            canvas.focus(); test(!tab(canvas) && picking,'Tab resumes picking');
            test(pickOperation({shiftKey:true})==='subtract' && pickOperation({metaKey:true})==='toggle','selection modifiers');
            const values=()=>[$('precisionValue').value,$('boundaryValue').value].join(',');
            const visible=id=>$(id).getClientRects().length>0;
            const faces=()=>{hover(0);return [...stage.highlight.faces].join(',')};
            const method=$('pickRangeMode');
            const selectMethod=value=>{method.value=value; method.dispatchEvent(new Event('change'))};
            const scale=id=>[$(id).previousElementSibling.textContent,$(id).nextElementSibling.textContent].join('/');
            const shortcutBelow=id=>{
              const range=$(id).getBoundingClientRect(), hint=$('pickRangeShortcut').getBoundingClientRect();
              return visible(id) && visible('pickRangeShortcut') && hint.top>=range.bottom &&
                hint.left<=range.right && hint.right>=range.left;
            };
            test(method.tagName==='SELECT' && method.value==='color' &&
              [...method.options].map(o=>o.value).join(',')==='color,boundary,brush' &&
              method.labels[0].textContent==='Selection method' && shortcutBelow('precision') &&
              !visible('boundary') && !visible('brushDiameter') && $('pickRangeShortcut').textContent.includes('⌘') &&
              scale('precision')==='Fine/Broad' && scale('boundary')==='Strict/Smooth' &&
              scale('brushDiameter')==='Small/Large','English selection methods, scales and shortcut');
            await receive({type:'language',en:false});
            test(method.labels[0].textContent==='选取方式' && scale('precision')==='精细/宽泛' &&
              scale('boundary')==='严格/平滑' && scale('brushDiameter')==='小/大' &&
              $('boundary').labels[0].textContent==='边界判定' && $('brushDiameter').labels[0].textContent==='球体大小' &&
              $('pickRangeShortcut').textContent.includes('向上增大'),'Chinese selection labels and shortcut');
            for (const [id,max] of [['precision','100'],['boundary','100'],['brushDiameter','500']])
              test($(id).type==='range' && $(id).min==='1' && $(id).max===max,'range limits '+id);
            change('precision',1);
            test(faces()==='0','finest color mode selects one face');
            change('precision',3);
            test(faces()==='0,1','slightly wider tolerance selects only matching original colors');
            selectMethod('boundary');
            test(!visible('precision') && shortcutBelow('boundary') && !visible('sameColorControl') &&
              faces()==='0,1','boundary mode crosses the flat surface');
            change('boundary',100);
            test(faces()==='0,1,2','smooth boundary mode crosses the fold');
            change('boundary',1);
            test(faces()==='0,1','strict boundary mode stops at the fold');
            selectMethod('color');
            test(values()==='3,1' && faces()==='0,1','mode switch restores color tolerance');
            change('precision',31);
            test(faces()==='0,1,2','broader color tolerance crosses a tint change and a fold');
            const box=canvas.getBoundingClientRect(), x=box.left+box.width/2, y=box.top+box.height/2;
            const wheel=(dx,dy,modifiers)=>canvas.dispatchEvent(new WheelEvent('wheel',{
              bubbles:true,cancelable:true,clientX:x,clientY:y,deltaX:dx,deltaY:dy,...modifiers
            }));
            const camera=()=>JSON.stringify([stage.zoom,...stage.pan]);
            const oldCamera=camera();
            const feedback=(id,value)=>{
              const tip=$('wheelValue'), r=tip.getBoundingClientRect();
              return !tip.hidden && tip.value.includes(t(id)) && tip.value.endsWith(value) &&
                Math.abs(r.x-x)<20 && Math.abs(r.y-y)<12;
            };
            wheel(64,0,{metaKey:true});
            test(!adjustWheel({altKey:true},0,-32) && !adjustWheel({ctrlKey:true},0,-32), 'Option and Control leave Mac sliders alone');
            test(values()==='31,1' && !visible('wheelValue'),'horizontal scroll leaves color mode alone');
            wheel(0,-64,{metaKey:true});
            test(values()==='33,1' && feedback('precision','33') && camera()===oldCamera,
              'Command scroll up increases color tolerance at the cursor');
            wheel(0,32,{metaKey:true});
            test(values()==='32,1' && feedback('precision','32'),'Command scroll down reduces color tolerance');
            const clampWheel=(id,max)=>{
              change(id,2); wheel(0,160,{metaKey:true}); test($(id).value==='1','lower limit '+id);
              change(id,max-1); wheel(0,-160,{metaKey:true}); test($(id).valueAsNumber===max,'upper limit '+id);
            };
            clampWheel('precision',100);
            selectMethod('boundary');
            wheel(-64,0,{metaKey:true});
            test(values()==='100,1' && !visible('wheelValue'),'horizontal scroll leaves boundary mode alone');
            wheel(2,-96,{metaKey:true});
            test(values()==='100,4' && feedback('boundary','4') && camera()===oldCamera,
              'Command scroll up smooths boundary at the cursor');
            wheel(0,32,{metaKey:true});
            test(values()==='100,3' && feedback('boundary','3'),'Command scroll down tightens boundary');
            clampWheel('boundary',100);
            change('boundary',1);
            wheel(0,-32,{shiftKey:true});
            test(values()==='100,1' && camera()!==oldCamera,'Shift scroll passes through to camera');
            selectMethod('color'); change('precision',1);
            commitFace(0,{button:0});
            selectMethod('boundary');
            test(draft?.size===1 && faces()==='0,1','selecting another mode preserves the existing draft');
            test(draft?.size===1 && stage.selectionVisible && $('next').disabled,'draft started');
            $('browseMode').click();
            test(!stage.selectionVisible && !$('next').disabled && !draft,'browse unblocked');
            $('next').click(); $('back').click(); test(step===1,'steps in browse');
            change('smooth',7); $('regroup').click();
            await receive({type:'grouping',count:4}); await grouped('g2',7);
            test($('regroup').disabled && $('cancelParams').hidden,'committed params');
            change('smooth',8); $('cancelParams').click(); test($('smooth').value==='7','new baseline');
            browsePick(0); test(stage.browseFilter===0 && !draft,'browse filter');
            $('pickMode').click(); test(draft?.size===1 && draft.covered[0] && stage.selectionVisible &&
              $('next').disabled && stage.browseFilter===-1,'resumed after regroup');
            $('undoPick').click(); test(!draft.size,'preserved undo');
            $('cancelDraft').click();
            // Two adjacent triangles form a square; the third is a disconnected island.
            buffers.vertices = new Float32Array([0,0,0,1,0,0,1,1,0,0,1,0,2,0,0,3,0,0,2,1,0]);
            buffers.faces = new Uint32Array([0,1,2,0,2,3,4,5,6]);
            buffers.adjacent = new Int32Array([-1,-1,1,0,-1,-1,-1,-1,-1]);
            buffers.labels = new Uint8Array([0,1,0]);
            await receive({type:'reading',name:'Patches.obj'});
            await receive({type:'mesh',id:'patch',info:{bounds:[0,0,0,3,1,0],height:3,modelObjects:[]}});
            await receive({type:'groups',mesh:'patch',id:'patch-groups',items:[
              {hex:'#FF0000',ratio:2/3,faces:2},{hex:'#AA0000',ratio:1/3,faces:1}],stats:{source:2,colors:2,smooth:5,gap:0}});
            $('pickMode').click(); $('pickScope').value='local'; $('pickScope').onchange();
            selectMethod('color'); change('precision',100);
            test(visible('sameColorControl') && localCandidate(0).faces.length===1,'same color limits color range');
            $('sameColor').click();
            test(localCandidate(0).faces.length===2,'broadest color range can cross simplified colors');
            $('sameColor').click();
            selectMethod('boundary'); change('boundary',100);
            test(!visible('sameColorControl') && localCandidate(0).faces.length===2,'surface boundary crosses simplified colors');
            selectMethod('brush');
            test(shortcutBelow('brushDiameter') && !visible('sameColorControl') && !visible('boundary') &&
              visible('brushUnits') && $('brushUnits').textContent.includes('千分比') &&
              $('regionCount').value.startsWith('0 '),'brush controls and empty count');
            clampWheel('brushDiameter',500);
            change('brushDiameter',2);
            wheel(0,-64,{metaKey:true}); test($('brushDiameter').value==='4','Command scroll up grows brush');
            wheel(0,32,{metaKey:true}); test($('brushDiameter').value==='3','Command scroll down shrinks brush');
            stage.az=-Math.PI/2; stage.el=Math.PI/2; stage.zoom=1; stage.pan=[0,0]; stage.render(false);
            const hit=(x,y)=>{
              const box=canvas.getBoundingClientRect(), pw=box.width/stage.panes.length;
              const k=stage.zoom*Math.min(pw,box.height)/(2*stage.radius);
              return {clientX:box.left+pw/2+(x-1.5)*k,clientY:box.top+box.height/2-(y-.5)*k,button:0};
            };
            const left=hit(.7,.3), right=hit(2.3,.3);
            test(stage.pick(left)===0 && stage.pick(right)===2,'live model surface hits');
            hover(0,left);
            test(Math.abs(stage.brushCursor?.radius-Math.sqrt(2.5)*3/1000)<1e-10 &&
              [...stage.highlight.faces].join(',')==='0','sphere and contact preview');
            const beforeStroke = canvas.getBoundingClientRect();
            brushStart(0,left);
            const duringStroke = canvas.getBoundingClientRect();
            test(beforeStroke.height===duringStroke.height && beforeStroke.y===duringStroke.y,'first stroke keeps the model under the brush');
            brushMove(2,right); brushMove(2,right); brushEnd(false);
            test(draft?.size===2 && draft.parts.length===1 && $('regionCount').value.startsWith('2 '),'one stroke with two islands');
            $('undoPick').click(); test(!draft.size && $('regionCount').value.startsWith('0 '),'undo whole stroke');
            $('redoPick').click(); test(draft.size===2 && $('regionCount').value.startsWith('2 '),'redo islands');
            brushStart(0,{...left,shiftKey:true}); brushEnd(false);
            test(draft.size===1 && draft.covered[2] && $('regionCount').value.startsWith('1 '),'erase contact only');
            $('browseMode').click(); test(!stage.brushCursor && !visible('selectedRegions'),'browse hides brush');
            $('pickMode').click(); test(draft.size===1 && visible('selectedRegions'),'resume brush selection');
            $('cancelDraft').click(); test($('regionCount').value.startsWith('0 '),'cleared count');
            $('excludeColors').click(); $('chooseExclusions').click();
            $('exclusionOptions').querySelectorAll('input')[1].click();
            $('exclusionsDialog').close();
            for (const mode of ['color','boundary']) {
              selectMethod(mode);
              test(!localCandidate(1) && localCandidate(0).faces.length===1,'excluded group in '+mode);
            }
            selectMethod('brush'); $('sampleExclusion').click();
            commitFace(2,right); commitFace(2,right);
            test(!draft && !brushEnabled() && $('chooseExclusions').textContent.endsWith('(2)'),'sample without painting or duplicates');
            window.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',cancelable:true}));
            test(brushEnabled() && selection.brushFaces([1,0,0],10).join(',')==='0','group and exact sample affect brush together');
            $('excludeColors').click();
            test(selection.brushFaces([1,0,0],10).length===3,'disable exclusion without losing choices');
            selectMethod('color'); change('precision',1); commitFace(0,left); $('commitDraft').click();
            const lastRow=groups.length-1;
            const rename=()=>$('rows').querySelector('tr[data-id="'+lastRow+'"] .renameRegion').click();
            rename(); $('regionNameInput').value='兔耳缝隙'; $('renameDialog').querySelector('.primary').click();
            await new Promise(resolve=>$('renameDialog').addEventListener('close',resolve,{once:true}));
            const rowName=()=>$('rows').querySelector('tr[data-id="'+lastRow+'"] .originalColor').textContent;
            test(rowName().includes('兔耳缝隙') && selection.payload().at(-1).name==='兔耳缝隙','renamed original list and export');
            undoObject(false); test(!rowName().includes('兔耳缝隙'),'undo rename');
            undoObject(true); test(rowName().includes('兔耳缝隙'),'redo rename');
            undoObject(false); undoObject(false);
            test(groups.length===2,'restore original rows for material matching');
            return true;
            """, arguments: [:], in: nil, contentWorld: .page)
        precondition(behavior as? Bool == true)
        // Exercise actual form submissions, row pickers, and delayed native responses.
        func batchMessages() -> [[String: Any]] {
            messages.received.filter { $0["action"] as? String == "mix" && $0["op"] as? String == "batch" }
        }
        func waitForBatch(_ count: Int) async throws -> [String: Any] {
            for _ in 0..<100 {
                let batches = batchMessages()
                if batches.count == count { return batches[count-1] }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            throw NSError(domain: "Expected exactly \(count) matching requests", code: 1)
        }
        func completeBatch(_ batch: [String: Any], _ mapping: [Int], pinned: [Bool]) async throws {
            let reply: [String: Any] = ["type":"mixResult", "token":batch["token"]!, "mapping":mapping,
                                        "pinned":pinned, "changed":false, "derived":false]
            let json = try JSONSerialization.data(withJSONObject: reply)
            try await check("receive(\(String(decoding: json, as: UTF8.self))); !mixBusy")
        }
        try await check("""
            const sampleFilaments = [
              {id:1,hex:'#FF0000',name:'Red',mixFamily:'PLA'},
              {id:2,hex:'#FFFFFF',name:'White',mixFamily:'PLA'},
              {id:3,hex:'#FFAAAA',name:'Pink',mixed:true,components:'1,2',ratios:'0.5,0.5'}];
            receive({type:'palette',id:'mix-palette',name:'PLA',items:sampleFilaments});
            setStep(2);
            const rowSelect=i=>$('rows').querySelector('tr[data-id="'+i+'"] .material select');
            const assignSlot=(i,value)=>{const s=rowSelect(i); s.value=value; s.dispatchEvent(new Event('change'))};
            assignSlot(1,2);
            const originalMap=String(choices), mixQ=$('enableMixDialog');
            $('allowMix').click();
            mixQ.open && ![...rowSelect(0).options].some(o=>o.value==='3') && !rowSelect(0).filamentActions.mix &&
              mixQ.querySelector('[value="enable"]').textContent==='仅启用' &&
              mixQ.querySelector('[value="match"]').textContent==='启用并进行自动匹配'
            """)
        try await check("mixQ.querySelector('[value=enable]').click(); !mixQ.open")
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("$('allowMix').checked") as? Bool == true { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try await check("""
            setStep(1); setStep(2);
            $('allowMix').checked && String(choices)===originalMap && !!rowSelect(0).filamentActions.mix &&
              [...rowSelect(0).options].some(o=>o.value==='3') && !$('openMix').hidden
            """)
        precondition(batchMessages().isEmpty)
        try await check("$('loadKit').click(); mixBusy && !mixQ.open")
        let kit = try await waitForBatch(1)
        let kitTargets = kit["targets"] as! [[String: Any]]
        precondition(kit["kit"] as? Bool == true && kit["rematch"] as? Bool == false &&
                     kitTargets[0]["keep"] as? Int == 1 && kitTargets[1]["pinned"] as? Int == 2)
        try await completeBatch(kit, [1,2], pinned:[false,true])
        try await check("assignSlot(0,3); mixBusy && !mixQ.open")
        let selectMix = try await waitForBatch(2)
        precondition((selectMix["targets"] as! [[String: Any]])[0]["pinned"] as? Int == 3)
        try await completeBatch(selectMix, [3,2], pinned:[true,true])
        try await check("$('allowMix').click(); mixBusy && !mixQ.open")
        let disable = try await waitForBatch(3)
        precondition(disable["enabled"] as? Bool == false && disable["rematch"] as? Bool == false)
        try await completeBatch(disable, [1,2], pinned:[false,true])
        try await check("""
            const disabledOkay=!$('allowMix').checked && String(choices)===originalMap;
            $('loadKit').click(); const asked=mixQ.open;
            mixQ.querySelector('[value=match]').click(); disabledOkay && asked
            """)
        let automatic = try await waitForBatch(4)
        let autoTargets = automatic["targets"] as! [[String: Any]]
        precondition(automatic["enabled"] as? Bool == true && automatic["kit"] as? Bool == true &&
                     automatic["rematch"] as? Bool == true && autoTargets[0]["keep"] == nil &&
                     autoTargets[0]["pinned"] == nil && autoTargets[1]["pinned"] as? Int == 2)
        try await completeBatch(automatic, [3,2], pinned:[false,true])
        try await check("""
            setStep(1); setStep(2); rows(); $('undoObject').click();
            !$('allowMix').checked && String(choices)===originalMap
            """)
        try await check("""
            $('redoObject').click(); const restoredMode=$('allowMix').checked && choices[0]===3;
            $('regenerateMix').click(); receive({type:'grouping',count:4}); restoredMode && !mixBusy
            """)
        let stale = try await waitForBatch(5)
        try await completeBatch(stale, [1,1], pinned:[false,false])
        try await check("choices[0]===3 && choices[1]===2")
        try await check("""
            phase=''; selected=0;
            filaments=[...filaments,{id:4,hex:'#0088AA',name:'Bambu PLA',mixFamily:'PLA'},
              {id:5,hex:'#AAFFEE',name:'Support',support:true,mixFamily:''}];
            rows(); $('openMix').click();
            const pct=selector=>Array.from(document.querySelectorAll(selector),el=>parseInt(el.textContent.split('·')[1]));
            const mixSlider=$('mixSlider');
            mixSlider.value=67; mixSlider.dispatchEvent(new Event('input'));
            $('mixDialog').open && !$('mixPair').hidden && String(pct('#mixPair .mixEnds span'))==='33,67' &&
              mixSlider.style.getPropertyValue('--mix-left')==='#FF0000'
            """)
        try await check("""
            document.querySelector('#mixParts .fp-trigger').click();
            const panel=$('mixDialog').querySelector('.fp-panel'), checked=panel.querySelector('[aria-selected=true]');
            const rect=checked.getBoundingClientRect();
            String([...panel.querySelectorAll('.fp-option')].map(el=>el.dataset.id))==='1,2,4' &&
              checked.querySelector('.fp-check').textContent==='✓' &&
              checked.contains(document.elementFromPoint(rect.x+12,rect.y+12))
            """)
        try await check("""
            panel.querySelector('[data-id="4"]').click(); $('thirdMix').click();
            const triangle=$('mixTriangle');
            triangle.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowUp',bubbles:true}));
            const percentages=pct('#mixTriple .mixEnds span,#mixTriple .mixApex');
            !$('mixTriple').hidden && $('mixPair').hidden && percentages[0]===41 &&
              percentages.reduce((a,b)=>a+b,0)===100 && Math.min(...percentages)>=10 &&
              $('mixPoint').style.left!=='' && triangle.getAttribute('aria-label').includes('#4')
            """)
        try await check("$('closeMix').click(); !$('mixDialog').open && !document.querySelector('.fp-panel')")
        try await load(object: true)
        try await check("""
            receive({type:'objectProject',name:'First.3mf',path:'/projects/First.3mf'});
            receive({type:'objects',objects:[{id:'1',name:'Cup'},{id:'2',name:'Base'}]});
            const checks=() => [...$('chooseObjectsList').querySelectorAll('input')].map(input => input.checked);
            receive({type:'chooseProjectObjects',ids:['2']});
            $('chooseObjectsDialog').open && String(checks())==='false,true' &&
            currentObjects.length===0 && !$('acceptObjects').disabled
            """)
        try await check("""
            $('chooseObjectsDialog').close('cancel'); $('objectList').click();
            const remembered=String(checks())==='false,true' && currentObjects.length===0;
            $('chooseObjectsDialog').close('cancel'); remembered
            """)
        precondition(!messages.received.contains { $0["action"] as? String == "select" })
        try await check("""
            receive({type:'chooseProjectObjects',ids:[]});
            const ambiguous=$('acceptObjects').disabled && String(checks())==='false,false';
            $('chooseObjectsDialog').close('cancel');
            receive({type:'chooseProjectObjects',ids:['1','2']});
            const suggested=String(checks())==='true,true' && currentObjects.length===0;
            $('acceptObjects').click();
            ambiguous && suggested && !$('chooseObjectsDialog').open
            """)
        // The dialog close event crosses the WK message bridge on a later run-loop turn.
        for _ in 0..<50 where !messages.received.contains(where: { $0["action"] as? String == "select" }) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        precondition(messages.received.contains { $0["action"] as? String == "select" &&
            $0["ids"] as? [String] == ["1", "2"] && $0["projectPath"] as? String == "/projects/First.3mf" })
        try await check("""
            receive({type:'selection',ids:['1','2']});
            const rect=id=>$(id).getBoundingClientRect();
            $('modelName').textContent==='First.3mf' && $('open').textContent==='更换项目…' &&
            $('objectList').textContent==='Cup、Base' && $('objectPickerLabel').textContent==='当前所选对象' &&
            rect('modelName').right<=rect('open').left && rect('open').right<rect('objectPicker').left &&
            $('destinationField').hidden && !$('lang')
            """)
        try await check("""
            const chooser=$('chooseObjectsDialog'), checkboxes=() => [...$('chooseObjectsList').querySelectorAll('input')];
            receive({type:'chooseProjectObjects'});
            chooser.open && Math.abs(chooser.offsetWidth-innerWidth/2)<=1 &&
            Math.abs(chooser.offsetHeight-innerHeight/2)<=1 &&
            document.activeElement===chooser && checkboxes().length===2 &&
            checkboxes().every(input => {
              const box=input.getBoundingClientRect();
              return input.checked && box.width===15 && box.height===15;
            })
            """)
        try await check("""
            chooser.close('cancel'); $('objectList').click();
            const reopened=chooser.open && document.activeElement===chooser && checkboxes().every(input => input.checked);
            chooser.close('cancel'); reopened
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
        print("PASS import and object headers, three local selection methods, spherical brush, connected region counts, scroll feedback, draft restoration, save targets, layout and shared language")
    }
}
