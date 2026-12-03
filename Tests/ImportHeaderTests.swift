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
            const values=()=>[$('precisionValue').value,$('boundaryValue').value].join(',');
            const visible=id=>$(id).getClientRects().length>0;
            const faces=()=>{hover(0);return [...stage.highlight.faces].join(',')};
            test($('colorRangeMode').checked && visible('precision') && !visible('boundary') &&
              visible('pickRangeShortcut') && $('pickRangeShortcut').textContent.includes('Option') &&
              $('precision').type==='range' && $('boundary').type==='range','default color mode and shortcut');
            change('precision',100);
            test(faces()==='0','finest color mode selects one face');
            $('boundaryRangeMode').click();
            test(!visible('precision') && visible('boundary') && visible('pickRangeShortcut') &&
              faces()==='0,1','boundary mode crosses the flat surface despite stored maximum color precision');
            change('boundary',0);
            test(faces()==='0,1,2','smooth boundary mode crosses the fold');
            change('boundary',100);
            $('colorRangeMode').click();
            test(values()==='100,100' && faces()==='0','mode switch restores color value');
            change('precision',70);
            test(faces()==='0,1,2','color mode crosses a fold despite stored maximum boundary precision');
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
            wheel(64,0,{altKey:true});
            test(values()==='70,100' && !visible('wheelValue'),'horizontal scroll leaves color mode alone');
            wheel(0,64,{altKey:true});
            test(values()==='72,100' && feedback('precision','72') && camera()===oldCamera,
              'vertical Option scroll adjusts color at the cursor');
            $('boundaryRangeMode').click();
            wheel(-64,0,{altKey:true});
            test(values()==='72,100' && !visible('wheelValue'),'horizontal scroll leaves boundary mode alone');
            wheel(2,-96,{altKey:true});
            test(values()==='72,97' && feedback('boundary','97') && camera()===oldCamera,
              'vertical Option scroll adjusts boundary at the cursor');
            wheel(0,-32,{shiftKey:true});
            test(values()==='72,97' && camera()!==oldCamera,'Shift scroll passes through to camera');
            $('colorRangeMode').click(); change('precision',100);
            commitFace(0,{button:0});
            $('boundaryRangeMode').click();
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
            $('colorRangeMode').click(); change('precision',0);
            test(visible('sameColorControl') && $('precisionPanel').contains($('sameColorControl')) &&
              localCandidate(0).faces.length===1,'same color limits color range');
            $('boundaryRangeMode').click(); change('boundary',0);
            test(!visible('sameColorControl') && localCandidate(0).faces.length===2,'surface boundary crosses simplified colors');
            $('brushMode').click(); change('brushDiameter',1);
            test(visible('brushDiameter') && !visible('sameColorControl') && !visible('boundary') &&
              $('regionCount').value.startsWith('0 '),'brush controls and empty count');
            wheel(0,64,{altKey:true}); test($('brushDiameter').value==='3','brush Option scroll');
            stage.az=-Math.PI/2; stage.el=Math.PI/2; stage.zoom=1; stage.pan=[0,0]; stage.render(false);
            const hit=(x,y)=>{
              const box=canvas.getBoundingClientRect(), pw=box.width/stage.panes.length;
              const k=stage.zoom*Math.min(pw,box.height)/(2*stage.radius);
              return {clientX:box.left+pw/2+(x-1.5)*k,clientY:box.top+box.height/2-(y-.5)*k,button:0};
            };
            const left=hit(.7,.3), right=hit(2.3,.3);
            test(stage.pick(left)===0 && stage.pick(right)===2,'live model surface hits');
            hover(0,left);
            test(stage.brushCursor?.radius===selection.brushRadius(3) &&
              [...stage.highlight.faces].join(',')==='0','sphere and contact preview');
            const beforeStroke = canvas.getBoundingClientRect();
            brushStart(0,left);
            const duringStroke = canvas.getBoundingClientRect();
            test(beforeStroke.height===duringStroke.height && beforeStroke.y===duringStroke.y,'first stroke keeps the model under the brush');
            brushMove(2,right); brushMove(2,right); brushEnd(false);
            test(draft?.size===2 && draft.parts.length===1 && $('regionCount').value.startsWith('2 '),'one stroke with two islands');
            $('undoPick').click(); test(!draft.size && $('regionCount').value.startsWith('0 '),'undo whole stroke');
            $('redoPick').click(); test(draft.size===2 && $('regionCount').value.startsWith('2 '),'redo islands');
            brushStart(0,{...left,button:2}); brushEnd(false);
            test(draft.size===1 && draft.covered[2] && $('regionCount').value.startsWith('1 '),'erase contact only');
            $('browseMode').click(); test(!stage.brushCursor && !visible('selectedRegions'),'browse hides brush');
            $('pickMode').click(); test(draft.size===1 && visible('selectedRegions'),'resume brush selection');
            $('cancelDraft').click(); test($('regionCount').value.startsWith('0 '),'cleared count');
            return true;
            """, arguments: [:], in: nil, contentWorld: .page)
        precondition(behavior as? Bool == true)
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
