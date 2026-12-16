import AppKit
import WebKit

private final class PreviewScrollInput: NSEvent {
  var precise = false
  var scrollPhase = NSEvent.Phase()
  var momentum = NSEvent.Phase()
  var flags = NSEvent.ModifierFlags()
  var horizontal: CGFloat = 0
  var vertical: CGFloat = 2
  override var scrollingDeltaX: CGFloat { horizontal }
  override var scrollingDeltaY: CGFloat { vertical }
  override var locationInWindow: NSPoint { NSPoint(x: 200, y: 200) }
  override var hasPreciseScrollingDeltas: Bool { precise }
  override var phase: NSEvent.Phase { scrollPhase }
  override var momentumPhase: NSEvent.Phase { momentum }
  override var modifierFlags: NSEvent.ModifierFlags { flags }
}

@main enum PreviewScrollTests {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      do {
        try await verify()
        exit(0)
      } catch {
        print(error)
        exit(1)
      }
    }
    app.run()
  }
  @MainActor static func verify() async throws {
    let resources = URL(fileURLWithPath: CommandLine.arguments[1])
    for isMesh in [true, false] {
      let directory = resources.appendingPathComponent(isMesh ? "Web" : "PrintCheck")
      let web = WKWebView(frame: .zero)
      let window = PandaKitWindow(
        size: NSSize(width: 800, height: 500), minimum: NSSize(width: 400, height: 300))
      let scrollTestFrame = window.frame
      if !isMesh {
        window.positionOnOpen(maximized: false)
        let normal = window.frame
        guard let screen = window.screen else { fatalError("Missing preview screen") }
        precondition(normal.width < screen.visibleFrame.width && normal.height < screen.visibleFrame.height)
        window.zoom(nil)
        precondition(window.frame != normal)
        window.zoom(nil)
        precondition(window.frame == normal, "Manual zoom should restore the review window to its normal size")
      }
      window.setFrame(scrollTestFrame, display: false)
      window.contentView = web
      window.configurePreviewScroll(web)
      window.orderBack(nil)
      if isMesh {
        let scripts = try ["preview-scroll.js", "mesh.js"].map {
          try String(contentsOf: directory.appendingPathComponent($0), encoding: .utf8)
        }.joined(separator: "\n")
        web.loadHTMLString(
          "<canvas data-preview-scroll style='width:790px;height:490px'></canvas><script>" + scripts
            + """
              ;const picks = [], adjustments = []
              const picker = {
                enabled: () => true, hover: () => {},
                adjustWheel(event, dx, dy) {
                  if (!event.metaKey && !event.altKey) return false
                  adjustments.push([event.shiftKey, event.altKey, event.ctrlKey, event.metaKey, dx, dy])
                  return true
                }
              }
              const subject = new MeshPreview(document.querySelector('canvas'), (face, event) => {
                picks.push([face, event.button, event.shiftKey, event.altKey])
              }, picker)
              </script>
              """,
          baseURL: nil)
      } else {
        web.loadFileURL(
          directory.appendingPathComponent("index.html"), allowingReadAccessTo: directory)
      }
      let ready = isMesh ? "typeof subject==='object'" : "typeof viewer==='object' && viewer!==null"
      var loaded = false
      for _ in 0..<100 {
        if (try? await web.evaluateJavaScript(ready)) as? Bool == true {
          loaded = true
          break
        }
        try await Task.sleep(nanoseconds: 100_000_000)
      }
      precondition(loaded)
      if !isMesh {
        _ = try await web.evaluateJavaScript(
          "pathOK=true;show();document.querySelector('#stage').style.cssText='position:fixed;inset:0;z-index:999';document.querySelector('#actions').hidden=true;void 0"
        )
      }
      let object = isMesh ? "subject" : "viewer"
      let query = "[NAME.zoom,...NAME.pan,NAME.az,NAME.el]".replacingOccurrences(of: "NAME", with: object)
      func state() async throws -> [Double] { try await web.evaluateJavaScript(query) as! [Double] }
      let e = PreviewScrollInput()
      let start = try await state()
      window.onPreviewScroll!(e)
      let wheel = try await state()
      precondition(wheel[0] > start[0], "wheel must zoom")
      e.precise = true
      e.scrollPhase = .changed
      window.onPreviewScroll!(e)
      let track = try await state()
      precondition(track[0] == wheel[0] && track[4] != wheel[4] && track[2] == wheel[2],
                   "Two fingers orbit around the center on empty space")
      e.flags = .shift
      window.onPreviewScroll!(e)
      let panned = try await state()
      precondition(panned[2] != track[2] && panned[4] == track[4], "Shift and two fingers pan")
      e.flags = []
      e.scrollPhase = []
      e.momentum = .changed
      window.onPreviewScroll!(e)
      let coast = try await state()
      precondition(coast[0] == track[0] && coast[4] != track[4], "momentum continues the gesture")
      e.momentum = []
      window.onPreviewScroll!(e)
      let smooth = try await state()
      precondition(smooth[0] > coast[0], "phase-less high-resolution wheel must zoom")
      if isMesh {
        e.horizontal = 6
        for flags: NSEvent.ModifierFlags in [.command, .option, [.shift, .option], [.option, .control], [.option, .command]] {
          e.flags = flags
          window.onPreviewScroll!(e)
          let modified = try await state()
          precondition(modified == smooth, "picker-consumed wheel must keep the camera still")
        }
        let forwarded = try await web.evaluateJavaScript("JSON.stringify(adjustments)") as! String
        precondition(forwarded == "[[false,false,false,true,-6,-2],[false,true,false,false,-6,-2],[true,true,false,false,-6,-2],[false,true,true,false,-6,-2],[false,true,false,true,-6,-2]]",
                     "native wheel axes and modifiers must reach the picker")
      }
      let target = "document.querySelector('canvas')"
      _ = try await web.evaluateJavaScript(
        "for(const [type,scale] of [['gesturestart',1],['gesturechange',1.2],['gestureend',1.2]]){const ev=new Event(type,{bubbles:true,cancelable:true});Object.assign(ev,{scale,clientX:200,clientY:200});"
          + target + ".dispatchEvent(ev)};void 0")
      let pinch = try await state()
      precondition(abs(pinch[0] / smooth[0] - 1.2) < 0.00001, "pinch must zoom once")
      do {
        _ = try await web.evaluateJavaScript("""
          window.orbitGestures = []
          document.querySelector('canvas').addEventListener('wheel', event => orbitGestures.push(event.pandaKitGestureID))
          """)
        for _ in 0..<2 {
          e.flags = []
          e.horizontal = 0
          e.vertical = 0
          e.scrollPhase = .began
          window.onPreviewScroll!(e)
          e.scrollPhase = .changed
          e.vertical = 2
          window.onPreviewScroll!(e)
          e.scrollPhase = []
          e.momentum = .changed
          window.onPreviewScroll!(e)
          e.momentum = []
        }
        let ids = try await web.evaluateJavaScript("orbitGestures") as! [Int]
        precondition(ids.count == 4 && ids[0] == ids[1] && ids[2] == ids[3] && ids[0] != ids[2],
                     "each native gesture and its momentum must share a distinct pivot")
      }
      if isMesh {
        try await verifySelection(web)
        try await verifyOrbitPivot(web)
        if CommandLine.arguments.count > 2 {
          try await verifyTexturedMesh(web, at: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
      } else {
        try await verifyPlateNavigation(web)
        try await verifyNativeRightDrag(web, window)
      }
      print(
        "PASS", isMesh ? "Color editor" : "Print Color Check",
        "mouse wheel, precise wheel, trackpad orbit, Shift-pan, momentum and pinch")
      window.orderOut(nil)
    }
  }

  @MainActor static func verifyPlateNavigation(_ web: WKWebView) async throws {
    _ = try await web.evaluateJavaScript("""
      (() => {
        const assert = (ok, reason) => { if (!ok) throw Error(reason) }
        const gl = viewer.canvas, box = gl.getBoundingClientRect(), half = box.width/2
        // Two overlapping beads at different depths, plus a far elevated bead.
        used = viewer.load(new Float32Array([
          10,4,10,20,4,10,3,2,0, 10,10,10,20,10,10,3,2,1, 12,10,15,18,10,15,2,1,2
        ]).buffer)
        original = ['#ff0000','#00ff00','#0000ff']
        cards.set(0,{slot:0, tray:'1',color:'#ff0000'})
        const restore = () => {
          viewer.reset()
          viewer.az = -Math.PI/2; viewer.el = 0
          viewer.panByPixels(7,-11)
          viewer.changeZoom(1.18)
          show()
        }
        restore()
        const unit = 2*viewer.panUnit/(Math.min(half,box.height)*viewer.zoom)
        const hit = {clientX:box.left+half*1.5+(16-viewer.center[0]-viewer.pan[0])/unit,
                     clientY:box.top+box.height/2-(9.02-viewer.center[2]-viewer.pan[1])/unit}
        const peer = {...hit,clientX:hit.clientX-half}, blank = {clientX:box.left+10,clientY:box.top+50}
        assert(viewer.pick(hit.clientX,hit.clientY)===0 && viewer.pick(peer.clientX,peer.clientY)===0,
               'front filament must be visible and pickable in both panes')
        assert(viewer.orbitPivotAt(blank)===null,'background cannot supply a surface pivot')
        const surface = viewer.orbitPivotAt(hit)
        assert(surface[1]+viewer.center[1]<3 && Math.abs(surface[2]+viewer.center[2]-9.02)<.06,
               'right-drag pivot must lie on the near face of the visible extrusion')
        const fixed = event => {
          const p=viewer.orbitPivotAt(event)
          assert(p && Math.hypot(...p.map((v,i)=>v-surface[i]))<.004, 'visible surface pivot moved')
        }
        // Synthetic events in WebKit have no device capture token.
        gl.setPointerCapture = () => {}
        const fire = (type, point, button=2, mods={}) => gl.dispatchEvent(new PointerEvent(type,{
          pointerId:1,pointerType:'mouse',button,bubbles:true,cancelable:true,...point,...mods}))
        const gesture = (button, start, dx, dy, mods={}) => {
          const end = {clientX:start.clientX+dx,clientY:start.clientY+dy}
          fire('pointerdown',start,button,mods)
          fire('pointermove',end,button,mods)
          fire('pointerup',end,button,mods)
        }
        const wheel = (pt,dx,dy,attrs,mods={})=>{
          const ev=new WheelEvent('wheel',{deltaX:dx,deltaY:dy,bubbles:true,cancelable:true,...pt,...mods})
          Object.assign(ev,attrs)
          gl.dispatchEvent(ev)
        }
        for (const mode of ['browse','inspect']) {
          setMode(mode)
          restore()
          gesture(2,hit,15,-6)
          fixed(hit); fixed(peer)
          assert(Math.abs(viewer.az+Math.PI/2+.135)<1e-8 && Math.abs(viewer.el+.054)<1e-8,
            'right-drag must orbit in either mode')
          assert(document.activeElement===gl && selection===-1,'navigation must focus the canvas and preserve selection')
          restore()
          const x = viewer.pan[0], az = viewer.az
          gesture(2,hit,15,7,{shiftKey:true})
          gesture(1,hit,15,7)
          assert(viewer.az===az && Math.abs(viewer.pan[0]-x+30*unit)<1e-7,'Shift+right and middle must pan')
          restore()
          gesture(0,hit,9,0,{shiftKey:true})
          assert(viewer.az!==az && selection===-1,'Shift+left drag must orbit')
          restore()
          gesture(2,hit,0,0)
          gesture(1,hit,0,0)
          assert(selection===-1,'navigation clicks must never pick filament')
          gesture(0,hit,1,0)
          assert(selection===(mode==='inspect'?0:-1),'only inspect mode should select a clicked filament')
          gesture(0,blank,0,0)
          assert(selection===-1,'a blank inspect click should clear the filter')
        }
        restore()
        wheel(hit,4,3,{pandaKitPan:true,pandaKitGestureID:1})
        wheel(blank,3,1,{pandaKitPan:true,pandaKitGestureID:1})
        fixed(hit); fixed(peer)
        restore()
        wheel(hit,0,-12,{pandaKitPan:false})
        fixed(hit); fixed(peer)
        const az = viewer.az
        fire('pointerdown',hit)
        fire('pointermove',{...hit,clientX:hit.clientX+16},2,{pointerId:2})
        assert(viewer.az===az,'secondary pointers must not commandeer the camera')
        fire('pointercancel',hit)
        fire('pointermove',{...hit,clientX:hit.clientX+16})
        fire('pointerdown',hit)
        window.dispatchEvent(new Event('blur'))
        fire('pointermove',{...hit,clientX:hit.clientX+16})
        assert(viewer.az===az,'cancelled or unfocused drag must stop')
        const ev = new MouseEvent('contextmenu',{bubbles:true,cancelable:true})
        assert(!gl.dispatchEvent(ev),'the browser menu must not interrupt right drag')
        delete gl.setPointerCapture
      })()
      """)
    print("PASS Print Color Check real bead picking, both panes and modes, drag pivot, mouse buttons, zoom anchor, momentum, focus and cancellation")
  }

  @MainActor static func verifyNativeRightDrag(_ web: WKWebView, _ window: NSWindow) async throws {
    let box = try await web.evaluateJavaScript("""
      window.trustedCapture = false
      canvas.addEventListener('gotpointercapture', e => { trustedCapture = e.isTrusted }, {once:true})
      viewer.reset()
      ;[canvas.clientWidth * .73, canvas.clientHeight / 2, viewer.az, viewer.el]
      """) as! [Double]
    func drag(shift: Bool) async throws -> [Double] {
      for (kind, distance) in [(NSEvent.EventType.rightMouseDown, 0.0), (.rightMouseDragged, 20.0), (.rightMouseUp, 20.0)] {
        let y = box[1] + distance/2
        let point = NSPoint(x: box[0] + distance, y: web.isFlipped ? y : web.bounds.height-y)
        let event = NSEvent.mouseEvent(with: kind, location: web.convert(point, to: nil),
          modifierFlags: shift ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0.5)!
        window.sendEvent(event)
        try await Task.sleep(nanoseconds: 40_000_000)
      }
      return try await web.evaluateJavaScript("[viewer.az,viewer.el,...viewer.pan]") as! [Double]
    }
    let orbit = try await drag(shift: false)
    let pan = try await drag(shift: true)
    let captured = try await web.evaluateJavaScript("trustedCapture") as? Bool
    precondition(captured == true && abs(orbit[0]-box[2]+0.18) < 0.0001 && abs(orbit[1]-box[3]-0.09) < 0.0001,
                 "AppKit secondary mouse events must capture the pointer and rotate")
    precondition(pan[0] == orbit[0] && pan[1] == orbit[1] && pan[2] != orbit[2] && pan[3] != orbit[3],
                 "Native Shift + right drag must pan")
    print("PASS AppKit right-button drag, trusted WebKit pointer capture and Shift + right pan")
  }

  // The optional fixture is a front-facing red/green OBJ imported by the packaged runtime.
  @MainActor static func verifyTexturedMesh(_ web: WKWebView, at folder: URL) async throws {
    func buffer(_ name: String) throws -> String {
      try Data(contentsOf: folder.appendingPathComponent(name + ".bin")).base64EncodedString()
    }
    let meta = try Data(contentsOf: folder.appendingPathComponent("mesh.json"))
    let result = try await web.evaluateJavaScript("""
      (() => {
        const bytes = s => Uint8Array.from(atob(s), c => c.charCodeAt(0))
        const mesh = \(String(decoding: meta, as: UTF8.self))
        const v = new Float32Array(bytes('\(try buffer("vertices"))').buffer)
        const f = new Uint32Array(bytes('\(try buffer("faces"))').buffer)
        const rgb = bytes('\(try buffer("rgb"))')
        subject.panes = ['raw']
        subject.selected = -1
        subject.slot = 0
        subject.geometry(v, f, new Uint8Array(mesh.faces), mesh.bounds, rgb)
        subject.render(false)
        const gl = subject.gl
        const pixels = new Uint8Array(gl.drawingBufferWidth * gl.drawingBufferHeight * 4)
        gl.readPixels(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight, gl.RGBA, gl.UNSIGNED_BYTE, pixels)
        let red = 0, green = 0
        for (let i = 0; i < pixels.length; i += 4) {
          if (pixels[i] > 120 && pixels[i+1] < 60) red++
          if (pixels[i+1] > 120 && pixels[i] < 60) green++
        }
        return [red, green]
      })()
      """) as? [Int]
    guard let counts = result, counts.count == 2, counts.allSatisfy({ $0 > 100 }) else {
      throw NSError(domain: "Textured WebGL preview", code: 1, userInfo: [
        NSLocalizedDescriptionKey: "Missing red/green texture pixels: \(String(describing: result))"
      ])
    }
    print("PASS textured mesh in WebKit · red/green pixels", counts)
  }

  @MainActor static func verifySelection(_ web: WKWebView) async throws {
    _ = try await web.evaluateJavaScript("""
      (() => {
        const canvas = subject.canvas
        canvas.style.cssText = 'width:160px;height:160px'
        subject.panes = ['after']
        subject.geometry([-1,0,-1, 1,0,-1, 1,0,1, -1,0,1], [0,1,2, 0,2,3],
          new Uint8Array([0,1]), [-1,0,-1,1,0,1])
        const colors = [{hex:'#D13258'}, {hex:'#6379ED'}]
        subject.colors(colors, [1,2], colors)
        function frame() {
          subject.render(false)
          return canvas.toDataURL()
        }
        const plain = frame()
        function verifyLayer(label, select, reset) {
          select()
          const visible = frame()
          if (visible === plain) throw Error(label + ' selection did not appear')
          subject.setSelectionVisible(false)
          if (frame() !== plain) throw Error(label + ' selection still visible in browse mode')
          subject.setSelectionVisible(true)
          if (frame() !== visible) throw Error(label + ' selection was lost')
          reset()
        }
        verifyLayer('color row', () => subject.selected = 1, () => subject.selected = -1)
        verifyLayer('slot filter', () => subject.slot = 2, () => subject.slot = 0)
        verifyLayer('hover', () => subject.hovered = 0, () => subject.hovered = null)
        verifyLayer('local candidate', () => subject.previewRegion({faces:[1],edges:[7]}),
          () => subject.previewRegion(null))
        verifyLayer('draft/object mask', () => subject.markFaces([1,0],1), () => subject.markFaces(null))

        // An object assignment overlays the same source color as the first triangle.
        subject.setFaceOwners([0,1], [0,0], [{},{modelObject:'part'}], [0,1])
        subject.slot = 1
        const firstFace = frame()
        subject.slot = 0
        subject.selected = 1
        subject.markFaces([1,0],1)
        const editing = frame()
        subject.setSelectionVisible(false)
        subject.setBrowseFilter(0,true)
        if (frame() !== firstFace) throw Error('local browse filter included a source-only match')
        subject.setBrowseFilter(0)
        if (frame() !== plain) throw Error('global browse filter lost an underlying source color')
        subject.setBrowseFilter(1)
        if (frame() === plain) throw Error('global browse filter failed to isolate the object')
        subject.setBrowseFilter()
        if (frame() !== plain) throw Error('clearing browse filter left the view muted')
        subject.setSelectionVisible(true)
        if (frame() !== editing) throw Error('browse filtering modified the draft or editing row')

        // Synthetic pointers have no device capture token. Dispatch through the canvas listeners.
        canvas.setPointerCapture = () => {}
        const rect = canvas.getBoundingClientRect()
        const center = rect.left + rect.width / 2, y = rect.top + rect.height / 2
        function fire(type, clientX, button, modifiers = {}) {
          canvas.dispatchEvent(new PointerEvent(type,
            {button, clientX, clientY:y, pointerId:1, pointerType:'mouse', ...modifiers}))
        }
        function gesture(button, modifiers = {}, distance = 0, x = center) {
          fire('pointerdown', x, button, modifiers)
          if (distance) fire('pointermove', x + distance, button, modifiers)
          fire('pointerup', x + distance, button, modifiers)
        }
        gesture(0, {shiftKey:true})
        gesture(2, {altKey:true})
        gesture(1)
        const az = subject.az, panX = subject.pan[0]
        gesture(0, {}, 16)
        gesture(2, {shiftKey:true}, 16)
        const browsePicks = []
        picker.browsePick = (face, event) => browsePicks.push([face, event.button, event.altKey])
        picker.enabled = () => false
        gesture(0, {altKey:true})
        gesture(2)
        gesture(1)
        gesture(0, {}, 16)
        gesture(2, {}, 16)
        if (browsePicks.length !== 1 || browsePicks[0][0] < 0 ||
            browsePicks[0][1] !== 0 || !browsePicks[0][2])
          throw Error('unexpected browse picks ' + JSON.stringify(browsePicks))
        if (picks.some(([face]) => face < 0) ||
            JSON.stringify(picks.map(pick => pick.slice(1))) !== '[[0,true,false]]')
          throw Error('unexpected click picks ' + JSON.stringify(picks))
        if (az === subject.az || panX === subject.pan[0]) throw Error('drag did not orbit and pan')

        // In brush mode the initial surface hit owns the gesture, including across the silhouette.
        picker.enabled = picker.brushEnabled = () => true
        const strokes = []
        picker.brushStart = (face, event) => strokes.push(['start', face, event.button, event.metaKey || event.shiftKey])
        picker.brushMove = face => strokes.push(['move', face])
        picker.brushEnd = cancelled => strokes.push(['end', cancelled])
        const blank = rect.left + 1
        const faceAt = x => subject.pick({clientX:x, clientY:y})
        for (const [button, modifiers, shouldPan] of [[0, {}, false], [2, {}, false], [2, {shiftKey:true}, true], [1, {}, true]]) {
          subject.reset()
          if (faceAt(blank) >= 0 || faceAt(center) < 0) throw Error('bad silhouette fixture')
          const az = subject.az, panX = subject.pan[0]
          gesture(button, modifiers, center - blank, blank)
          const orbited = az !== subject.az, panned = panX !== subject.pan[0]
          if (orbited !== !shouldPan || panned !== shouldPan || strokes.length)
            throw Error('background drag crossed onto mesh without retaining its camera gesture')
        }
        subject.reset()
        const pickCount = picks.length
        let edge = blank
        while (edge < center && faceAt(edge) < 0) edge++
        gesture(0, {}, 1, edge - 1)
        if (picks.length !== pickCount || strokes.length) throw Error('short background drag selected a face')

        for (const [button,mods,pan] of [[2,{},false],[2,{shiftKey:true},true],[1,{},true]]) {
          const az = subject.az, x = subject.pan[0]
          gesture(button, mods, 16)
          if ((subject.az !== az) === pan || (pan && subject.pan[0] === x) || strokes.length)
            throw Error('wrong camera action or brush stroke on model')
        }
        subject.reset()
        const brushAz = subject.az, brushPanX = subject.pan[0]
        for (const mods of [{metaKey:true},{shiftKey:true}]) {
          const button = 0
          fire('pointerdown', center, button, mods)
          fire('pointermove', blank, button)
          fire('pointermove', center, button)
          fire('pointerup', center, button)
          const moves = strokes.slice(1,-1)
          if (strokes[0]?.[0] !== 'start' || strokes[0][2] !== button || !strokes[0][3] ||
              !moves.length || !moves.every(([type,face]) => type === 'move' && face >= 0) ||
              JSON.stringify(strokes.at(-1)) !== '["end",false]')
            throw Error('interrupted or invalid on-mesh brush stroke')
          strokes.length = 0
        }
        if (subject.az !== brushAz || subject.pan[0] !== brushPanX) throw Error('brush stroke moved camera')
        gesture(1, {}, 16)
        if (subject.pan[0] === brushPanX || strokes.length) throw Error('middle drag must pan on mesh')
      })()
      """)
    print("PASS Color editor modifier input, drag navigation, browse filtering and selection restoration")
  }

  @MainActor static func verifyOrbitPivot(_ web: WKWebView) async throws {
    _ = try await web.evaluateJavaScript("""
      (() => {
        const canvas = subject.canvas
        canvas.style.cssText = 'width:480px;height:190px'
        subject.panes = ['raw','reduced','after']
        // A sloped, translated surface makes losing the depth of the hit observable.
        subject.geometry([2,5,6, 6,7,6, 6,7,10, 2,5,10], [0,1,2, 0,2,3],
          new Uint8Array([0,1]), [2,5,6,6,7,10])
        subject.panByPixels(8, -6)
        subject.changeZoom(1.35)
        const box = canvas.getBoundingClientRect()
        const start = {clientX:box.left+420, clientY:box.top+74}
        const second = {clientX:box.left+224, clientY:box.top+110}
        function hit(event) {
          const pos = subject.surfacePoint(subject.pick(event), event)
          if (!pos) throw Error('missing surface under orbit test cursor')
          return pos
        }
        function assertFixed(expected, event) {
          const pos = hit(event)
          if (Math.hypot(...pos.map((v,i) => v-expected[i])) > 0.0001)
            throw Error('surface point moved under cursor: ' + expected + ' -> ' + pos)
        }
        function pointer(type, event) {
          canvas.dispatchEvent(new PointerEvent(type, {button:2, pointerId:1, ...event}))
        }
        function wheel(gestureID, event, dx, dy) {
          const wheel = new WheelEvent('wheel', {cancelable:true, deltaX:dx, deltaY:dy, ...event})
          Object.assign(wheel, {pandaKitPan:true, pandaKitGestureID:gestureID})
          canvas.dispatchEvent(wheel)
        }
        const original = hit(start), az = subject.az, el = subject.el
        pointer('pointerdown', start)
        for (const [dx,dy] of [[23,12],[34,-15]]) {
          const moved = {clientX:start.clientX+dx, clientY:start.clientY+dy}
          pointer('pointermove', moved)
          assertFixed(original, start)
          assertFixed(original, {...start, clientX:start.clientX-320})
        }
        pointer('pointerup', start)
        if (subject.az === az || subject.el === el) throw Error('right drag did not rotate')
        // The next gesture starts in a different pane. Changing cursor position
        // during momentum must not replace the hit picked at the start.
        const next = hit(second), beforeWheel = subject.az
        wheel(42, second, 8, 4)
        wheel(42, start, 15, -2)
        assertFixed(next, second)
        if (subject.az === beforeWheel) throw Error('two-finger gesture did not rotate')
        const last = hit(start)
        wheel(43, start, -12, 5)
        assertFixed(last, start)
      })()
      """)
    print("PASS cursor-centered right drag and two-finger orbit on a panned, zoomed, three-pane mesh")
  }
}
