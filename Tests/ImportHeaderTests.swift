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
        window.orderBack(nil)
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
            const rawPointer=()=>{const r=canvas.getBoundingClientRect(); return {button:0,
              clientX:r.left+(stage.panes.indexOf('raw')+.5)*r.width/stage.panes.length,clientY:r.top+r.height/2}};
            const faces=()=>{hover(0,rawPointer());return [...stage.highlight.faces].join(',')};
            const method=$('pickRangeMode');
            const selectMethod=value=>{method.value=value; method.dispatchEvent(new Event('change'))};
            const scale=id=>[$(id).previousElementSibling.textContent,$(id).nextElementSibling.textContent].join('/');
            const shortcutBelow=id=>{
              const range=$(id).getBoundingClientRect(), hint=$('pickRangeShortcut').getBoundingClientRect();
              return visible(id) && visible('pickRangeShortcut') && hint.top>=range.bottom &&
                hint.left<=range.right && hint.right>=range.left;
            };
            test(method.tagName==='SELECT' && method.value==='color' &&
              [...method.options].map(o=>o.value).join(',')==='color,boundary,brush,guided' &&
              method.labels[0].textContent==='Selection method' && shortcutBelow('precision') &&
              !visible('boundary') && !visible('brushDiameter') && $('pickRangeShortcut').textContent.includes('⌘') &&
              scale('precision')==='Fine/Broad' && scale('boundary')==='Sharp/Smooth' &&
              scale('brushDiameter')==='Small/Large','English selection methods, scales and shortcut');
            await receive({type:'language',en:false});
            test(method.labels[0].textContent==='选取方式' && scale('precision')==='精细/宽泛' &&
              scale('boundary')==='清晰/平滑' && scale('brushDiameter')==='小/大' &&
              $('boundary').labels[0].textContent==='边界判定' && $('brushDiameter').labels[0].textContent==='球体大小' &&
              $('pickRangeShortcut').textContent.includes('向上增大'),'Chinese selection labels and shortcut');
            for (const [id,max] of [['precision','100'],['boundary','180'],['brushDiameter','500']])
              test($(id).type==='range' && $(id).min===(id==='boundary'?'0':'1') && $(id).max===max,'range limits '+id);
            change('precision',1);
            test(faces()==='0','finest color mode selects one face');
            change('precision',3);
            test(faces()==='0,1','slightly wider tolerance selects only matching original colors');
            selectMethod('boundary');
            test(!visible('precision') && shortcutBelow('boundary') && $('boundary').valueAsNumber===45 && !visible('sameColorControl') &&
              faces()==='0,1','boundary mode crosses the flat surface');
            change('boundary',89); test(faces()==='0,1','89 degrees stops before a right angle');
            change('boundary',90); test(faces()==='0,1,2','90 degrees includes a right angle');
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
              change(id,2); wheel(0,160,{metaKey:true}); test($(id).value===$(id).min,'lower limit '+id);
              change(id,max-1); wheel(0,-160,{metaKey:true}); test($(id).valueAsNumber===max,'upper limit '+id);
            };
            clampWheel('precision',100);
            selectMethod('boundary');
            wheel(-64,0,{metaKey:true});
            test(values()==='100,1' && !visible('wheelValue'),'horizontal scroll leaves boundary mode alone');
            wheel(2,-96,{metaKey:true});
            test(values()==='100,4' && feedback('boundary','4°') && camera()===oldCamera,
              'Command scroll up smooths boundary at the cursor');
            wheel(0,32,{metaKey:true});
            test(values()==='100,3' && feedback('boundary','3°'),'Command scroll down tightens boundary');
            clampWheel('boundary',180);
            change('boundary',1);
            wheel(0,-32,{shiftKey:true});
            test(values()==='100,1' && camera()!==oldCamera,'Shift scroll passes through to camera');
            selectMethod('color'); change('precision',1);
            commitFace(0,rawPointer());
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
            $('tableArea').click();
            test(selected===-1 && stage.browseFilter===-1 && $('all').hidden,'blank list space clears the browse filter');
            browsePick(0);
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
            test(visible('sameColorControl') && localCandidate(0,'raw').faces.length===1,'same color limits color range');
            $('sameColor').click();
            test(localCandidate(0,'raw').faces.length===2,'broadest color range can cross simplified colors');
            $('sameColor').click();
            selectMethod('boundary'); change('boundary',0);
            test(!visible('sameColorControl') && localCandidate(0,'raw').faces.length===2,'surface boundary crosses simplified colors');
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
            const inPane=(pane,x,y)=>{
              const p=hit(x,y);
              p.clientX+=stage.panes.indexOf(pane)*canvas.getBoundingClientRect().width/stage.panes.length;
              return p;
            };
            const pair=[...stage.panes];
            selectMethod('color'); change('precision',3); $('sameColor').click();
            for (const layout of [pair,['reduced','raw','after']]) {
              changePanes(layout);
              for (const pane of ['raw','reduced']) {
                stage.render(false);
                const p=inPane(pane,.3,.7), face=stage.pick(p);
                test(face===1,'same surface under the main pointer in '+pane);
                hover(face,p);
                const expected=pane==='raw'?'0,1':'1';
                test([...stage.highlight.faces].sort().join()===expected,'hover samples '+pane);
                commitFace(face,p);
                test([...draft.faces()].join()===expected,'click agrees with hover in '+pane);
                $('commitDraft').click();
                test(groups.at(-1).hex===(pane==='raw'?'#FF0000':'#AA0000'),'saved sample comes from '+pane);
                undoObject(false);
              }
            }
            const initialFilaments=filaments, initialChoices=choices;
            filaments=[{id:9,hex:'#294F83',name:'Blue'}]; choices=[9,9]; rows();
            $('sameColor').click();
            stage.render(false);
            const materialHit=inPane('after',.3,.7), materialFace=stage.pick(materialHit);
            hover(materialFace,materialHit);
            test(materialFace===1 && [...stage.highlight.faces].sort().join()==='0,1','third pane joins matching filament across target colors');
            commitFace(materialFace,materialHit); $('commitDraft').click();
            test(groups.at(-1).hex==='#294F83','saved sample comes from filament pane');
            undoObject(false);
            filaments=initialFilaments; choices=initialChoices; rows();
            changePanes(pair); selectMethod('brush');
            const left=hit(.7,.3), right=hit(2.3,.3);
            test(stage.pick(left)===0 && stage.pick(right)===2,'live model surface hits');
            const edgeSwitch=$('showSelectionEdges');
            test(visible('showSelectionEdges') && edgeSwitch.checked &&
              $('selectedRegions').nextElementSibling===edgeSwitch.parentElement &&
              edgeSwitch.parentElement.nextElementSibling===$('prepaintTools'),'edge switch initially on and next to selection count');
            test(visible('prepaint') && !$('prepaint').checked && !visible('prepaintColor'),'prepaint initially off');
            const editsBeforePaint=selection.payload().length;
            const choosePaint=hex=>{
              if ($('targetColorMenu').hidden) $('prepaintColor').click();
              $('targetHex').value=hex;
              $('customColorForm').requestSubmit();
            };
            const samplePixel=(x,y,pane=0)=>{
              stage.render(false);
              const e=hit(x,y);
              e.clientX+=pane*canvas.getBoundingClientRect().width/stage.panes.length;
              const p=stage.pointerPixel(e), gl=stage.gl, pixel=new Uint8Array(4);
              gl.readPixels(p.x,p.y,1,1,gl.RGBA,gl.UNSIGNED_BYTE,pixel);
              return pixel;
            };
            const dominant=(x,y,c,pane=0)=>{
              const rgb=samplePixel(x,y,pane);
              return rgb[3]===255 && rgb[c]>150 && rgb[c]>3*rgb[(c+1)%3] && rgb[c]>3*rgb[(c+2)%3];
            };
            const differs=(a,b)=>a.some((value,i)=>value!==b[i]);
            const comparisonPixel=pane=>samplePixel(.7,.3,stage.panes.indexOf(pane));
            filaments=[{id:9,hex:'#294F83',name:'Blue'}]; choices=[9,9]; rows();
            changePanes(['after','raw','reduced']);
            const rawUnselected=comparisonPixel('raw'), filamentUnselected=comparisonPixel('after');
            brushStart(0,inPane('raw',.7,.3)); brushEnd(false); stage.clearHover(false);
            const rawHighlight=comparisonPixel('raw'), filamentHighlight=comparisonPixel('after');
            test(draft?.size===1 && rawHighlight[3]===255 && filamentHighlight[3]===255 &&
              differs(rawUnselected,rawHighlight) && differs(filamentUnselected,filamentHighlight),'normal selection highlight on both reference panes');
            $('cancelDraft').click();
            changePanes(pair);
            $('prepaint').click();
            test(visible('prepaintColor') && visible('targetColorMenu') && visible('existingTargets') &&
              visible('projectColors') && visible('customColorForm'),'same target menu in toolbar');
            const card=$('prepaintColor');
            const checkCard=(name,hex,source)=>{
              const swatch=card.querySelector('.swatch'), expected=document.createElement('span');
              expected.style.backgroundColor=hex;
              test(swatch.getBoundingClientRect().width>0 && swatch.style.backgroundColor===expected.style.backgroundColor &&
                card.querySelector('strong').innerText===name && card.querySelector('.code').innerText===hex &&
                card.querySelector('small').innerText===source && card.getAttribute('aria-label').includes(source) &&
                card.scrollHeight<=card.clientHeight+1 && card.scrollWidth<=card.clientWidth+1,'visible prepaint details '+[name,hex,source]);
            };
            const targetOptionButton=$('existingTargets').querySelector('button');
            const targetColorCode=targetOptionButton.querySelector('.code').textContent;
            const targetColorName=targetOptionButton.querySelector('.named').firstChild.textContent;
            targetOptionButton.click(); checkCard(targetColorName,targetColorCode,'已有目标色');
            const filmOptions=[
              {id:2,hex:'#483D8B',colorName:{zh:'紫罗兰',en:'Violet'},name:'Bambu PLA Basic'},
              {id:6,hex:'#483D8B',colorName:{zh:'深蓝',en:'Deep blue'},name:'Bambu PLA Sparkle'}
            ];
            for (const [i,film] of filmOptions.entries()) {
              card.click();
              await receive({type:'targetProjectColors',request:targetEditor.request,items:filmOptions});
              $('projectColors').children[i].click();
              checkCard(film.colorName.zh,film.hex,'项目耗材 · #'+film.id+' · '+film.name);
            }
            await receive({type:'language',en:true}); checkCard('Deep blue','#483D8B','Project filament · #6 · Bambu PLA Sparkle');
            await receive({type:'language',en:false});
            choosePaint('#483D8B'); checkCard(colorName('#483D8B',false),'#483D8B','自选颜色');
            choosePaint('#00FF00');
            brushStart(0,hit(.7,.3)); brushEnd(false); stage.clearHover(false);
            test(!differs(rawHighlight,comparisonPixel('raw')) && dominant(.7,.3,1,1) && dominant(2.3,.3,0,1),
              'only the brushed target face takes the preview color');
            const edgePixels=phase=>{
              stage.render(false,phase);
              const p=stage.pointerPixel(hit(.5,.5)), gl=stage.gl, pixels=new Uint8Array(32*32*4);
              gl.readPixels(p.x-16,p.y-16,32,32,gl.RGBA,gl.UNSIGNED_BYTE,pixels);
              return pixels;
            };
            const beforeEdges=edgePixels(0), historyCount=draft.parts.length, regionCount=$('regionCount').value;
            test(differs(beforeEdges,edgePixels(.5)),'selection edge animates by default');
            edgeSwitch.click();
            const noEdges=edgePixels(0);
            test(differs(beforeEdges,noEdges) && !differs(noEdges,edgePixels(.5)),'turning off removes animated outline');
            test(!differs(rawHighlight,comparisonPixel('raw')) && dominant(.7,.3,1,1) && draft.size===1 && draft.parts.length===historyCount &&
              $('regionCount').value===regionCount && selection.payload().length===editsBeforePaint,'hidden edge preserves source highlight, target preview and history');
            edgeSwitch.click();
            test(!differs(beforeEdges,edgePixels(0)),'turning edges back on restores the original outline');
            choosePaint('#0000FF');
            for (const layout of [['after','raw','reduced'],['reduced','after']]) {
              changePanes(layout);
              test((!layout.includes('raw') || !differs(rawHighlight,comparisonPixel('raw'))) &&
                !differs(filamentHighlight,comparisonPixel('after')) && dominant(.7,.3,2,layout.indexOf('reduced')) &&
                draft.size===1 && selection.payload().length===editsBeforePaint,'changing paint recolors only the target pane: '+layout.join(','));
            }
            changePanes(pair);
            brushStart(0,{...hit(.7,.3),shiftKey:true}); brushEnd(false); stage.clearHover(false);
            test(!draft.size && dominant(.7,.3,0,1),'eraser restores underlying target color');
            $('undoPick').click(); test(draft.size===1 && dominant(.7,.3,2,1),'undo restores target paint');
            $('redoPick').click(); test(!draft.size && dominant(.7,.3,0,1),'redo removes target paint');
            $('undoPick').click();
            $('prepaint').click(); test(draft.size===1 && !dominant(.7,.3,2,1) && !differs(rawHighlight,comparisonPixel('raw')),
              'turning preview off restores the regular target highlight and preserves the source highlight');
            $('prepaint').click(); $('existingTargets').querySelector('button').click();
            choosePaint('#00FF00'); $('cancelDraft').click();
            test(!stage.draftPaintHex && dominant(.7,.3,0,1) && selection.payload().length===editsBeforePaint,'cancel discards preview');
            filaments=initialFilaments; choices=initialChoices; rows();
            brushStart(0,hit(.7,.3)); brushEnd(false); $('commitDraft').click();
            const paintedRow=groups.length-1;
            test(groups[paintedRow].hex==='#00FF00' && groups[paintedRow].sourceColor &&
              selection.payload().at(-1).colorRow===paintedRow && selection.target.colors[selection.target.ids[0]].hex==='#00FF00','prepaint commits target color');
            const mergeRow=id=>$('rows').querySelector('tr[data-id="'+id+'"]');
            const checkedRows=()=>[...$('rows').querySelectorAll('input:checked')].map(c=>Number(c.closest('tr').dataset.id));
            mergeRow(paintedRow).querySelector('.originalColor').click();
            $('multiRows').click();
            test(checkedRows().join()===String(paintedRow) && mergeRow(paintedRow).classList.contains('selected') &&
              $('mergeCount').textContent.endsWith(' 1') && stage.markedIndexCount===3 &&
              $('commitMerge').disabled,'multi-select starts with just the selected local color object and its faces');
            $('tableArea').click();
            test(checkedRows().join()===String(paintedRow) && stage.markedIndexCount===3,'blank space preserves active multi-selection');
            mergeRow(1).querySelector('input').click();
            test(mergeRows.size===2 && !$('mergeColor').disabled,'another object can be added to the preselection');
            const mergeMenu=$('mergeColor'), mergeOption=id=>document.querySelector('.fp-panel .fp-option[data-id="'+id+'"]');
            mergeMenu.filamentButton.click();
            const defaultRegion=originalColorName(groups[paintedRow],selection.originalColorSummaries()[paintedRow]);
            test(mergeOption(paintedRow).innerText.includes(defaultRegion) && mergeOption(paintedRow).innerText.includes('#00FF00'),
              'unnamed local merge option includes the current region label and target color');
            mergeOption(paintedRow).click();
            mergeRow(paintedRow).querySelector('input').click();
            test(checkedRows().join()==='1','the preselected object can be unchecked');
            $('cancelMerge').click();
            $('next').click();
            mergeRow(0).querySelector('.originalColor').click();
            test(selected===0 && !$('all').hidden,'clicking a color row filters the model');
            mergeRow(0).querySelector('.area').click();
            test(selected===0,'click inside a color row stays distinct from blank list space');
            $('tableArea').click();
            test(selected===-1 && stage.selected===-1 && !$('rows').querySelector('tr.selected') &&
              $('allPreview').hidden && $('all').hidden,'blank list space shows all colors in matching');
            mergeRow(0).querySelector('.originalColor').click(); $('multiRows').click();
            test(checkedRows().join()==='0','filament matching preselects the current global color including row zero');
            $('cancelMerge').click(); $('multiRows').click();
            test(!checkedRows().length && !stage.markedIndexCount,'no current color starts multi-select empty');
            $('cancelMerge').click(); $('back').click();
            startDraft(paintedRow); choosePaint('#0000FF'); $('commitDraft').click();
            test(groups[paintedRow].hex==='#0000FF' && !draft,'recolor existing selection without changing faces');
            undoObject(false); test(groups[paintedRow].hex==='#00FF00','undo existing selection recolor');
            undoObject(false); test(groups.length===2 && selection.payload().length===editsBeforePaint,'one undo removes region and its paint');
            $('prepaint').click();
            const mainMarker = canvas.nextElementSibling;
            const moveMain = p => canvas.dispatchEvent(new PointerEvent('pointermove',{
              clientX:p.clientX,clientY:p.clientY,pointerType:'mouse',bubbles:true}));
            moveMain(left);
            hover(0,left);
            test(mainMarker.classList.contains('previewPointer') && getComputedStyle(canvas).cursor==='none' &&
              canvas.matches('.brushing.brushContact') && getComputedStyle(mainMarker,'::before').content==='none',
              'only the projected brush sphere is visible over a face');
            test(Math.abs(stage.brushCursor?.radius-Math.sqrt(2.5)*3/1000)<1e-10 &&
              [...stage.highlight.faces].join(',')==='0','sphere and contact preview');
            test(visible('probeGaps') && !visible('gapPercent') && !$('probeGaps').checked,'gap tool starts off');
            $('probeGaps').click();
            test(visible('gapPercent') && $('gapPercentValue').value==='25','gap threshold appears');
            change('brushDiameter',130); change('gapPercent',40);
            const gapPoint = hit(.56,.44);
            gapPoint.clientX += canvas.getBoundingClientRect().width / stage.panes.length;
            const gapSeed = stage.pick(gapPoint);
            test(gapSeed===0,'main pointer on the wider background');
            hover(gapSeed,gapPoint);
            test(stage.highlight?.faces.join(',')==='1','reduced pane previews the small neighboring band');
            change('gapPercent',1);
            brushStart(gapSeed,gapPoint); brushEnd(false);
            test(!draft && !brushContact(gapSeed,gapPoint).faces.length,'empty probe starts no draft');
            change('gapPercent',40);
            test(!brushContact(0,hit(.56,.44)).faces.length,'same raw color gives no patch in original pane');
            brushStart(gapSeed,gapPoint); brushEnd(false);
            test(draft?.size===1 && draft.covered[1] && !draft.covered[0],'paint matches the gap preview');
            $('undoPick').click(); test(!draft.size,'undo gap stroke'); $('cancelDraft').click();
            $('probeGaps').click(); change('brushDiameter',3);
            test(!visible('gapPercent') && brushContact(0,left).faces.join(',')==='0','ordinary brush restored');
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
            const clearExcluded=$('clearExcludedColors');
            test(!visible('clearExcludedColors'),'clear hidden while exclusions are off');
            $('excludeColors').click();
            test(visible('clearExcludedColors') && clearExcluded.disabled && clearExcluded.textContent==='清空' &&
              clearExcluded.previousElementSibling===$('chooseExclusions') && clearExcluded.nextElementSibling===$('sampleExclusion'),'empty exclusion toolbar');
            $('chooseExclusions').click();
            $('exclusionOptions').querySelectorAll('input')[1].click();
            $('exclusionsDialog').close();
            for (const mode of ['color','boundary']) {
              selectMethod(mode);
              test(!localCandidate(1,'raw') && localCandidate(0,'raw').faces.length===1,'excluded group in '+mode);
            }
            selectMethod('brush'); $('sampleExclusion').click();
            const sampleAt=p=>commitFace(stage.pick(p),p);
            const pointIn=(pane)=>{const p=hit(2.3,.3);return {...p,clientX:p.clientX+pane*canvas.getBoundingClientRect().width/stage.panes.length}};
            const reducedPoint=pointIn(stage.panes.indexOf('reduced'));
            moveMain(reducedPoint);
            test(getComputedStyle(canvas).cursor==='none' && !canvas.classList.contains('brushing') &&
              getComputedStyle(mainMarker,'::before').backgroundImage.includes('svg'),'custom exclusion pipette');
            sampleAt(reducedPoint);
            test(!selection.selectable(0) && !selection.selectable(2),'sample target color under main pointer in reduced pane');
            const toast=$('exclusionToast'), count=$('chooseExclusions');
            test(!toast.hidden && toast.querySelector('code').textContent==='#FF0000' && count.textContent==='已排除 2 种颜色','target color confirmation');
            const repeated=pointIn(stage.panes.indexOf('reduced')); sampleAt(repeated);
            test(toast.textContent.includes('已在排除色中') && count.textContent==='已排除 2 种颜色','duplicate sample feedback');
            hover(2,repeated);
            test([...$('pickCards').children].filter(el=>!el.hidden).length===1 && $('peerPointers').hidden,'only the active pane shows sampling feedback');
            $('chooseExclusions').click(); $('clearExclusions').click();
            test(![...$('exclusionOptions').querySelectorAll('input')].some(c=>c.checked) && $('clearExclusions').disabled &&
              selection.selectable(0) && selection.selectable(1) && selection.selectable(2),'clear samples and groups together');
            $('exclusionOptions').querySelectorAll('input')[1].click();
            $('exclusionsDialog').close(); $('sampleExclusion').click();
            sampleAt(pointIn(stage.panes.indexOf('raw'))); sampleAt(pointIn(stage.panes.indexOf('raw')));
            test(!draft && !brushEnabled() && count.textContent==='已排除 2 种颜色' &&
              toast.querySelector('code').textContent==='#EB0000','exact raw sample without painting or duplicates');
            window.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',cancelable:true}));
            test(brushEnabled() && selection.brushFaces([1,0,0],10).join(',')==='0','group and exact sample affect brush together');
            brushStart(0,left); brushEnd(false);
            test(draft?.size===1 && draft.covered[0] && !clearExcluded.disabled,'brush draft before clearing exclusions');
            clearExcluded.click();
            test(!$('exclusionsDialog').open && clearExcluded.disabled && count.textContent==='已排除 0 种颜色' && $('excludeColors').checked &&
              selection.brushFaces([1,0,0],10).length===3 && draft.size===1 && draft.covered[0],'toolbar clear releases all colors and preserves the draft');
            $('chooseExclusions').click();
            test(!$('exclusionOptions').querySelector(':checked') && $('clearExclusions').disabled,'dialog reflects toolbar clear');
            $('exclusionsDialog').close(); $('cancelDraft').click();
            const savedPanes=preferences[step], savedChoices=choices, savedFilaments=filaments;
            preferences[step]=['after','raw','reduced'];
            filaments=[{id:9,hex:'#294F83',name:'Blue'}]; choices=[9,0]; rows();
            $('sampleExclusion').click(); const materialPoint=pointIn(0); sampleAt(materialPoint);
            test(!clearExcluded.disabled && toast.querySelector('code').textContent==='#294F83' && !selection.selectable(0) && selection.selectable(1),
              'filament sample follows active pane and material across faces');
            const targetPoint=pointIn(2); sampleAt(targetPoint);
            test(toast.querySelector('code').textContent==='#FF0000' && count.textContent==='已排除 2 种颜色','reordered third pane samples target');
            const outside={clientX:canvas.getBoundingClientRect().left-2,clientY:materialPoint.clientY};
            sampleAt(outside); test(count.textContent==='已排除 2 种颜色','background does not sample');
            const emptySlot=hit(.2,.8); sampleAt(emptySlot);
            test(toast.textContent===t('unassigned') && count.textContent==='已排除 2 种颜色','unassigned surface is not a filament color');
            preferences[step]=savedPanes; choices=savedChoices; filaments=savedFilaments; rows();
            $('excludeColors').click();
            test(selection.brushFaces([1,0,0],10).length===3,'disable exclusion without losing choices');
            selectMethod('guided');
            const settled = async () => { for(let i=0;i<120 && draft?.guide?.pending;i++) await new Promise(r=>setTimeout(r,10)) };
            test(visible('guideInclude') && visible('guideReach') && !visible('brushPanel'),'fourth tool');
            const guidePoint=hit(.7,.3), guideFace=stage.pick(guidePoint);
            test(guideFace===0,'guided stroke hits the model after toolbar reflow');
            brushStart(guideFace,guidePoint); brushEnd(false); await settled();
            test(!draft.size && draft.guide.preview.includes(0) && !$('applyGuide').disabled,'positive visible surface preview');
            $('guideProtect').click(); brushStart(guideFace,guidePoint); brushEnd(false); await settled();
            test(!draft.guide.preview.length && $('applyGuide').disabled,'protection overrides previous mark');
            $('undoPick').click(); await settled(); test(draft.guide.preview.includes(0),'undo guide stroke');
            $('redoPick').click(); await settled(); test(!draft.guide.preview.length,'redo guide stroke');
            $('undoPick').click(); await settled();
            $('browseMode').click();test(!stage.guideFaces.length,'browse hides marks');$('pickMode').click();await settled();
            test(draft.guide.preview.includes(0),'resuming restores preview');
            $('applyGuide').click();test(draft.size===1 && !draft.guide && !$('commitDraft').disabled,'accept into editable selection');
            $('undoPick').click();test(!draft.size,'undo accepted preview');
            $('cancelDraft').click();
            selectMethod('color'); change('precision',1); commitFace(0,left); $('commitDraft').click();
            const lastRow=groups.length-1;
            const rename=()=>$('rows').querySelector('tr[data-id="'+lastRow+'"] .renameRegion').click();
            rename(); const dialog=$('renameDialog'), field=$('regionNameInput'), rect=el=>el.getBoundingClientRect();
            const label=dialog.querySelector('label'), actions=dialog.querySelector('.dialogActions');
            test(dialog.scrollWidth===dialog.clientWidth && rect(label).bottom<=rect(field).top &&
              rect(field).right<rect(dialog).right && rect(field).bottom<rect(actions).top &&
              getComputedStyle(field).textAlign!=='right','rename layout fits inside dialog');
            $('regionNameInput').value='兔耳缝隙'; $('renameDialog').querySelector('.primary').click();
            await new Promise(resolve=>$('renameDialog').addEventListener('close',resolve,{once:true}));
            const rowName=()=>$('rows').querySelector('tr[data-id="'+lastRow+'"] .originalColor').textContent;
            test(rowName().includes('兔耳缝隙') && selection.payload().at(-1).name==='兔耳缝隙','renamed original list and export');
            mergeRow(lastRow).querySelector('.originalColor').click(); $('multiRows').click();
            mergeRow(0).querySelector('input').click(); mergeMenu.filamentButton.click();
            const namedOption=mergeOption(lastRow);
            test(namedOption.innerText.includes('兔耳缝隙') && namedOption.getAttribute('aria-label').includes('兔耳缝隙') &&
              !mergeOption(0).innerText.includes('兔耳缝隙'),'only the named local merge candidate displays the custom name');
            namedOption.click();
            test(mergeMenu.value===String(lastRow) && mergeMenu.filamentButton.innerText.includes('兔耳缝隙') &&
              !$('commitMerge').disabled,'choosing the named candidate retains its row identity and visible name');
            $('cancelMerge').click();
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
        // Exercise the row action, batch reply and shaded model together. Two vertical
        // walls of different heights use the same color object and gradient material.
        try await check("""
            const wallVertices=[-2,0,0,-.2,0,0,-.2,0,4,-2,0,4,.2,0,0,2,0,0,2,0,2,.2,0,2],
              wallFaces=[0,1,2,0,2,3,4,5,6,4,6,7], wallOwners=new Uint8Array(4),
              wallParts=[{start:0,count:2},{start:2,count:2}];
            stage.geometry(wallVertices,wallFaces,wallOwners,[-2,0,0,2,0,4],
              new Uint8Array(12).fill(190),false,wallOwners,groups,wallOwners,wallParts);
            select(-1,false);
            changePanes(['raw','reduced','after']);
            stage.az=-Math.PI/2; stage.el=0; stage.zoom=1; stage.pan=[0,0];
            const wallPixel=(pane,x,z)=>{
              stage.render(false);
              const canvas=stage.canvas, rect=canvas.getBoundingClientRect(), width=rect.width/3;
              const k=Math.min(width,rect.height)/(2*stage.radius);
              const p=stage.pointerPixel({clientX:rect.left+width*(stage.panes.indexOf(pane)+.5)+x*k,
                clientY:rect.top+rect.height/2-(z-2)*k});
              const gl=stage.gl, rgb=new Uint8Array(4);
              gl.readPixels(p.x,p.y,1,1,gl.RGBA,gl.UNSIGNED_BYTE,rgb);
              if (rgb[3]!==255) throw Error('Gradient sample missed the model: '+[pane,x,z,rgb]);
              return [...rgb];
            };
            const compareReference=()=>['raw','reduced'].map(p=>wallPixel(p,-1,2).join()).join('/');
            const referenceBefore=compareReference();
            const solidBefore=wallPixel('after',-1,0.5);
            document.querySelector('tr[data-id="0"] .material .fp-trigger').click();
            const addGradient=[...document.querySelectorAll('.fp-panel button')].find(b=>b.textContent.includes('渐变'));
            addGradient.click();
            $('gradientDialog').open && $('applyGradient').disabled
            """)
        for _ in 0..<100 {
            if messages.received.contains(where: { $0["op"] as? String == "preview" && $0["gradient"] != nil }) { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let gradPreview = messages.received.last { $0["op"] as? String == "preview" && $0["gradient"] != nil }!
        let previewToken = gradPreview["token"] as! Int
        try await check("""
            receive({type:'mixResult', token:\(previewToken), gradient:{stops:['#0000FF','#FF0000']}});
            const chainRows=() => [...$('chainStops').children];
            const chainInput=i=>chainRows()[i].querySelector('input');
            const intervals=()=>[...$('chainIntervals').children];
            const stopIds=()=>chainRows().map(row=>row.querySelector('select').value).join();
            const originalStops=stopIds();
            $('chainAdd').click();
            $('gradientPair').getAttribute('aria-pressed')==='true' && chainRows().length===2 && intervals().length===1 &&
              !$('gradientRanges').hidden && $('chainAdd').hidden && $('chainAdd').disabled &&
              +$('gradientBottomRatio').value===100 && +$('gradientTopRatio').value===0 &&
              $('gradientMulti').textContent.includes('Beta') &&
              $('gradientBetaHint').textContent==='多色渐变目前为实验功能。受拓竹官方切片算法限制，实际渐变效果可能不稳定，请按需尝试。' &&
              $('gradientLabels').textContent.includes('颜色比例') && $('gradientLabels').textContent.includes('高度位置') &&
              chainRows().every(row=>row.lastElementChild.disabled) &&
              $('chainSample').style.backgroundImage===$('gradientSample').style.backgroundImage
            """)
        try await check("""
            $('gradientBottomRatio').value=78;
            $('gradientBottomRatio').dispatchEvent(new Event('input'));
            $('gradientAddPoint').click();
            $('gradientPlot').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight',shiftKey:true}));
            $('gradientScope').value='part'; $('gradientScope').dispatchEvent(new Event('change'));
            $('gradientMulti').click();
            intervals().at(-1).click();
            chainRows().length===3 && intervals().length===2 && $('gradientRanges').hidden &&
              $('gradientPoints').children.length===3 && $('gradientScope').value==='part'
            """)
        try await check("""
            chainRows()[0].lastElementChild.click();
            chainRows().length===2 && intervals().length===1 && originalStops===stopIds() &&
              !$('gradientRanges').hidden && +$('gradientBottomRatio').value===78 &&
              $('gradientPoints').children.length===3 && $('gradientScope').value==='part'
            """)
        let pairToken = messages.received.last { $0["op"] as? String == "preview" && ($0["slots"] as? [Int])?.count == 2 }!["token"] as! Int
        try await check("""
            receive({type:'mixResult',token:\(pairToken),gradient:{stops:['#0000FF','#FF0000']}});
            $('applyGradient').click();
            !$('gradientDialog').open && mixBusy
            """)
        let gradBatch = try await waitForBatch(6)
        let manual = gradBatch["manual"] as! [String:Any], recipe = manual["gradient"] as! [String:Any]
        precondition(manual["index"] as? Int == 0 && recipe["perPart"] as? Bool == true &&
                     recipe["positions"] == nil && (manual["slots"] as? [Int])?.count == 2 &&
                     (recipe["points"] as? [[Double]])?.first == [0,0.78])
        let batchToken = gradBatch["token"] as! Int
        try await check("""
            const rampSlot={id:6,hex:'#880088',name:'Gradient',mixed:true,components:'1,2',ratios:'0.5,0.5',
              gradient:{perPart:true,range:[.9,.1],points:[],stops:['#FF0000','#00FF00','#0000FF']}};
            receive({type:'mixResult',token:\(batchToken),changed:true,derived:true,id:'gradient-palette',
              mapping:[6,2],pinned:[true,true],items:[...filaments,rampSlot]});
            const bottom=wallPixel('after',-1,.3), middle=wallPixel('after',-1,2), wallTop=wallPixel('after',-1,3.7);
            const shortTop=wallPixel('after',1,1.85);
            !mixBusy && choices[0]===6 && bottom[0]>bottom[2]+100 && middle[1]>middle[0]+100 &&
              wallTop[2]>wallTop[0]+100 && shortTop[2]>shortTop[1]+90 && compareReference()===referenceBefore
            """)
        try await check("""
            rampSlot.gradient={...rampSlot.gradient,perPart:false}; select(-1,false);
            const shared=wallPixel('after',1,1.85);
            rampSlot.gradient={...rampSlot.gradient,stops:['#0000FF','#00FF00','#FF0000']};
            select(-1,false);
            const reversed=wallPixel('after',-1,3.7);
            choices[0]=3; select(-1,false);
            shared[1]>shared[2]+90 && reversed[0]>reversed[2]+100 &&
              wallPixel('after',-1,.5).join()===solidBefore.join() && compareReference()===referenceBefore
            """)
        // Drive the multi-color entry through the same dialog and native request.
        try await check("""
            gradientEditor.open(0);
            $('gradientMulti').click();
            const strip=$('chainSample').getBoundingClientRect();
            const detailStrip=$('gradientSample').getBoundingClientRect();
            $('gradientRanges').hidden && chainRows().length===3 && !$('chainAdd').hidden &&
              intervals().length===2 && intervals()[0].getAttribute('aria-pressed')==='true' &&
              $('sampleTop').textContent==='100%' && $('sampleBottom').textContent==='50%' &&
              detailStrip.height>detailStrip.width &&
              ! $('gradientScope').disabled && $('gradientScope').value==='object' &&
              +chainInput(0).value===100 && +chainInput(2).value===0 &&
              strip.height>strip.width && strip.left>=chainRows()[0].getBoundingClientRect().right
            """)
        try await check("""
            const setTop=id=>{
              const selector=chainRows()[0].querySelector('select');
              selector.value=id;selector.dispatchEvent(new Event('change'));
            };
            const topBefore=stopIds().split(',')[0];
            setTop(stopIds().split(',')[1]);
            const pure=$('gradientGraph').hidden && !$('gradientSolid').hidden && !$('chainAdd').disabled;
            $('gradientPair').click();
            const pairOnly=chainRows().length===2 && $('chainAdd').hidden;
            $('gradientMulti').click();
            const restoredPure=!$('gradientSolid').hidden && chainRows().length===3;
            setTop(topBefore);
            const keyPoint=key=>$('gradientPlot').dispatchEvent(new KeyboardEvent('keydown',{key,shiftKey:true}));
            const ends=()=>[...$('gradientPoints').children].map(c=>[c.cx.baseVal.value,c.cy.baseVal.value]);
            const [lo,hi]=ends();
            keyPoint('ArrowRight'); keyPoint('ArrowUp');
            const bottomMoves=ends().length===2 && ends()[0][0]>lo[0] && ends()[0][1]===lo[1];
            keyPoint(']'); keyPoint('ArrowLeft'); keyPoint('ArrowDown');
            const topMoves=ends().length===2 && ends()[1][0]<hi[0] && ends()[1][1]===hi[1] && !$('chainReset').disabled;
            $('gradientAddPoint').click();
            const mid=ends()[1];
            $('gradientPureEnds').click();
            const restoredEnds=JSON.stringify(ends())===JSON.stringify([lo,mid,hi]) && $('gradientPureEnds').disabled;
            $('chainReset').click();
            pure && pairOnly && restoredPure && $('gradientSolid').hidden && bottomMoves && topMoves && restoredEnds &&
              ends()[0][0]===lo[0] && ends()[1][0]===hi[0] && $('chainReset').disabled
            """)
        try await check("""
            const handle=$('chainSample').querySelector('.chain-handle');
            const changeStop=(button,key)=>button.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true}));
            changeStop(handle,'ArrowUp');
            const positionsChanged=+chainInput(1).value===50.01 && handle.style.bottom==='50.01%';
            $('chainEven').click();
            const beforeMove=stopIds();
            changeStop(chainRows()[0].querySelector('.stop-grip'),'End');
            const moved=stopIds()===beforeMove.split(',').slice(1).concat(beforeMove.split(',')[0]).join();
            changeStop(chainRows().at(-1).querySelector('.stop-grip'),'Home');
            positionsChanged && moved && beforeMove===stopIds() && +chainInput(1).value===50 &&
              chainRows().every(row=>row.lastElementChild.querySelector('svg') && !row.querySelector('label').textContent.includes('%'))
            """)
        try await check("""
            $('chainAdd').click();
            chainInput(1).value=20; chainInput(1).dispatchEvent(new Event('input'));
            chainRows().length===4 && $('applyGradient').disabled && $('gradientStatus').textContent.includes('相邻')
            """)
        try await check("""
            chainInput(1).value=75; chainInput(1).dispatchEvent(new Event('input'));
            intervals().at(-1).click();
            const beforeCurve=$('gradientSample').style.backgroundImage;
            $('gradientAddPoint').click();
            $('gradientPlot').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight',shiftKey:true}));
            $('gradientSample').style.backgroundImage!==beforeCurve &&
              $('sampleBottom').textContent==='0%' && $('chainCurrent').textContent.startsWith('区间 3')
            """)
        try await check("""
            $('chainReverse').click();
            $('gradientScope').value='part'; $('gradientScope').dispatchEvent(new Event('change'));
            +chainInput(2).value===25 && chainInput(0).disabled && chainInput(3).disabled &&
              intervals()[0].dataset.segment==='2' && intervals()[0].getAttribute('aria-pressed')==='true' &&
              $('gradientPoints').children.length===3
            """)
        for _ in 0..<100 {
            if messages.received.contains(where: { ($0["gradient"] as? [String:Any])?["perPart"] as? Bool == true &&
                ($0["slots"] as? [Int])?.count == 4 }) { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let chainToken = messages.received.last { ($0["slots"] as? [Int])?.count == 4 }!["token"] as! Int
        try await check("""
            receive({type:'mixResult',token:\(chainToken),gradient:{stops:['#FF0000','#00FF00','#0000FF','#FF0000']}});
            const wholeStrip=$('chainSample').getBoundingClientRect();
            $('chainSample').dispatchEvent(new MouseEvent('click',{clientY:wholeStrip.bottom-wholeStrip.height*.1}));
            !$('applyGradient').disabled && $('chainSample').style.backgroundImage.includes('to top') &&
              intervals().at(-1).getAttribute('aria-pressed')==='true' &&
              $('sampleTop').textContent==='25%' && $('sampleBottom').textContent==='0%' &&
              $('gradientPoints').children.length===2 && $('chainReset').disabled &&
              $('chainHighlight').style.backgroundImage===$('gradientSample').style.backgroundImage
            """)
        try await check("""
            intervals()[0].click();
            $('gradientPoints').children.length===3 && !$('chainReset').disabled
            """)
        try await check("""
            $('applyGradient').click(); !$('gradientDialog').open && mixBusy
            """)
        let chainBatch = try await waitForBatch(7)
        let chainManual = chainBatch["manual"] as! [String:Any]
        let chainGradient = chainManual["gradient"] as! [String:Any]
        let curves = chainGradient["curves"] as! [[[Double]]]
        precondition((chainManual["slots"] as? [Int])?.count == 4 && chainGradient["perPart"] as? Bool == true &&
                     curves == [[],[],[[0,0],[0.5,0.45],[1,1]]])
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
        try await check("""
            step=2; groupID='edit'; paletteID='materials';
            groups=[{hex:'#123456',faces:1,ratio:1}]; choices=[1];
            selection=new LocalSelection([0],[-1,-1,-1],[1],groups,null,new Uint8Array([18,52,86]));
            filaments=[{id:1,hex:'#123456',name:'PLA'}];
            receive({type:'saving'});
            receive({type:'error',channel:'export',code:'projectChanged',message:'raw engine error'});
            $('reloadProject').click(); $('keepCopy').click();
            !$('projectConflict').hidden && $('add').hidden && $('save').hidden &&
            !$('reloadProject').disabled && !$('keepCopy').disabled &&
            !$('status').textContent.includes('raw engine error')
            """)
        for action in ["copyObject", "reloadObjectProject"] {
            precondition(messages.received.contains { $0["action"] as? String == action &&
                $0["projectPath"] as? String == "/other/Second.3mf" })
        }
        try await check("""
            receive({type:'reloadingObject'});
            const busy=$('reloadProject').disabled && $('keepCopy').disabled;
            receive({type:'error',channel:'objectReload',message:'missing file'});
            const retry=groups.length===1 && choices[0]===1 && !$('keepCopy').disabled && !$('reloadProject').disabled;
            receive({type:'saved',name:'/copies/Second-matched.3mf'});
            const kept=!$('projectConflict').hidden && $('status').textContent.includes('/copies/Second-matched.3mf');
            receive({type:'reading'}); busy && retry && kept && $('projectConflict').hidden
            """)
        print("PASS import and object headers, four local selection methods, active-pane color range, spherical brush, connected region counts, scroll feedback, draft restoration, save targets, layout and shared language")
    }
}
