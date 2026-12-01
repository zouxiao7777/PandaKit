import AppKit
import WebKit

private final class PreviewScrollInput: NSEvent {
  var precise = false
  var scrollPhase = NSEvent.Phase()
  var momentum = NSEvent.Phase()
  override var scrollingDeltaX: CGFloat { 0 }
  override var scrollingDeltaY: CGFloat { 2 }
  override var locationInWindow: NSPoint { NSPoint(x: 200, y: 200) }
  override var hasPreciseScrollingDeltas: Bool { precise }
  override var phase: NSEvent.Phase { scrollPhase }
  override var momentumPhase: NSEvent.Phase { momentum }
  override var modifierFlags: NSEvent.ModifierFlags { [] }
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
            + ";const subject=new MeshPreview(document.querySelector('canvas'),()=>{});</script>",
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
          "pathOK=true;viewer.radius=10;viewer.draw=()=>{};document.querySelector('#stage').style.cssText='position:fixed;inset:0;z-index:999';document.querySelector('#actions').hidden=true;void 0"
        )
      }
      let object = isMesh ? "subject" : "viewer"
      let query = "[NAME.zoom,...NAME.pan]".replacingOccurrences(of: "NAME", with: object)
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
      precondition(
        track[0] == wheel[0] && track[2] != wheel[2], "two-finger vertical scroll must pan")
      e.scrollPhase = []
      e.momentum = .changed
      window.onPreviewScroll!(e)
      let coast = try await state()
      precondition(coast[0] == track[0] && coast[2] != track[2], "momentum must pan")
      e.momentum = []
      window.onPreviewScroll!(e)
      let smooth = try await state()
      precondition(smooth[0] > coast[0], "phase-less high-resolution wheel must zoom")
      let target = isMesh ? "document.querySelector('canvas')" : "stage"
      _ = try await web.evaluateJavaScript(
        "for(const [type,scale] of [['gesturestart',1],['gesturechange',1.2],['gestureend',1.2]]){const ev=new Event(type,{bubbles:true,cancelable:true});Object.assign(ev,{scale,clientX:200,clientY:200});"
          + target + ".dispatchEvent(ev)};void 0")
      let pinch = try await state()
      precondition(abs(pinch[0] / smooth[0] - 1.2) < 0.00001, "pinch must zoom once")
      print(
        "PASS", isMesh ? "Color editor" : "Print Color Check",
        "mouse wheel, precise wheel, trackpad pan, momentum and pinch")
      window.orderOut(nil)
    }
  }
}
