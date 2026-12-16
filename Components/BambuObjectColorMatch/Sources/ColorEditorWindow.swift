import AppKit
import UniformTypeIdentifiers
import WebKit

struct Failure: LocalizedError {
  let reason: String
  init(_ s: String) { reason = s }
  var errorDescription: String? { reason }
}
struct ProjectChangedOnDisk: LocalizedError {
  let detail: String
  var errorDescription: String? { detail }
}
func run(_ exe: URL, _ args: [String], cancellation: BlenderCancellation? = nil) throws -> Data {
  let process = Process()
  let pipe = Pipe()
  process.executableURL = exe
  process.arguments = args
  process.standardOutput = pipe
  process.standardError = pipe
  var env = ProcessInfo.processInfo.environment
  env.removeValue(forKey: "PYTHONPATH")
  env.removeValue(forKey: "PYTHONHOME")
  env["OPENBLAS_NUM_THREADS"] = "1"
  env["PYTHONNOUSERSITE"] = "1"
  env["PYTHONDONTWRITEBYTECODE"] = "1"
  process.environment = env
  if let cancellation { try cancellation.launch(process) } else { try process.run() }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  try cancellation?.check()
  guard process.terminationStatus == 0 else {
    let lines = String(decoding: data.suffix(3500), as: UTF8.self).components(
      separatedBy: .newlines)
    let detail =
      lines.last(where: { $0.contains("Error: ") }) ?? lines.last(where: { !$0.isEmpty })
      ?? "Process failed"
    if detail.hasPrefix("ProjectChangedError:") || detail.hasPrefix("project.ProjectChangedError:") {
      throw ProjectChangedOnDisk(detail: detail)
    }
    throw Failure(detail)
  }
  return data
}
struct MissingBlender: LocalizedError {
  var errorDescription: String? {
    "此操作需要 Blender，可在「3D渲染引擎」中安装。 / This operation requires Blender. Open 3D rendering engine to install it."
  }
}

struct Engine {
  let blender: URL?
  let python: URL, scripts: URL
  init(_ choice: ModelEngine = .current) throws {
    if choice == .blender {
      guard let runtime = BlenderRuntime.installed() else { throw MissingBlender() }
      blender = runtime.executable
      python = runtime.python
    } else {
      blender = nil
      python = Bundle.main.resourceURL!.appendingPathComponent("Runtime/bin/python3")
      guard FileManager.default.isExecutableFile(atPath: python.path) else {
        throw Failure("内置 Python 缺失，请重新安装 PandaKit。 / Bundled Python is missing. Reinstall PandaKit.")
      }
    }
    scripts = Bundle.main.resourceURL!.appendingPathComponent("Engine")
  }
  func perform(_ args: [String]) throws {
    _ = try run(python, [scripts.appendingPathComponent("project.py").path] + args)
  }
}
final class LocalContent: NSObject, WKURLSchemeHandler {
  let root: URL, web: URL
  init(_ root: URL) {
    self.root = root
    web = Bundle.main.resourceURL!.appendingPathComponent("Web")
  }
  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    guard let u = task.request.url, u.host == "app" else { return }
    let parts = u.pathComponents.filter { $0 != "/" }
    var file: URL?
    if parts.count == 1,
      [
        "import.html", "import.js", "import.css", "mesh.js", "preview-scroll.js", "preview-modes.js", "preview-modes.css",
        "filament-picker.js", "filament-picker.css", "local-selection.js", "guided-selection.js", "color-names.js", "mix.js", "gradient-editor.js", "gradient-editor.css", "physical-filaments.js",
      ]
      .contains(parts[0])
    {
      file = web.appendingPathComponent(parts[0])
    }
    if parts.count == 3, parts[0] == "data", UUID(uuidString: parts[1]) != nil,
      ["vertices.bin", "faces.bin", "regions.bin", "region-slots.bin", "labels.bin", "base.bin", "target.bin", "rgb.bin", "adjacent.bin", "split-neighbors.bin", "area.bin"]
        .contains(parts[2])
    {
      file = root.appendingPathComponent(parts[1]).appendingPathComponent(parts[2])
    }
    guard let f = file, let data = try? Data(contentsOf: f, options: .mappedIfSafe) else {
      task.didFailWithError(Failure("Resource unavailable"))
      return
    }
    let mime = [
      "html": "text/html; charset=utf-8", "js": "application/javascript", "css": "text/css",
      "bin": "application/octet-stream",
    ][f.pathExtension]!
    task.didReceive(
      HTTPURLResponse(
        url: u, statusCode: 200, httpVersion: "HTTP/1.1",
        headerFields: [
          "Content-Type": mime, "Access-Control-Allow-Origin": "*", "Cache-Control": "no-store",
        ])!)
    task.didReceive(data)
    task.didFinish()
  }
  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
enum Entry {
  case importHome(pid_t?, String? = nil)
  case source(URL, pid_t? = nil, String? = nil)
  case edit(EditTarget?)
  case project(URL)
  case projectPanel
  var isImport: Bool {
    switch self {
    case .importHome, .source: return true
    default: return false
    }
  }
}

final class ColorEditorWindow: NSObject, WKScriptMessageHandler, NSWindowDelegate {
  var showDependencies: (() -> Void)?
  private var canvasLookup: Task<Void, Never>?
  var root = files.temporaryDirectory.appendingPathComponent(
    "bambu-object-color-" + UUID().uuidString)
  let queue = DispatchQueue(label: "local.bambu.object.colors", qos: .userInitiated)
  var web: WKWebView!, window: PandaKitWindow!, ready = false, dirty = false, drafting = false, pausedDraft = false, saving = false
  var project: URL?, selectedIDs: [String] = [], lastWritten: URL?, ticket = UUID()
  // A standardized file URL can change its spelling after the file is moved.
  private(set) var projectPath = ""
  var pendingObjectReload: PendingStudioReload?
  var objectTarget: EditTarget?
  var objects = [[String: Any]]()
  var pendingEntry: Entry?, importing = true
  lazy var colors = ColorWorkspace(self) {
    willSet {
      colors.cancelRead()
      colors.modelKey = UUID()
      colors.groupKey = UUID()
      colors.paletteKey = UUID()
    }
  }
  private let landing = ImportLanding()
  private var landingPID: pid_t?
  private var landingIdentity: String?
  var lastStudioPID: pid_t?
  var en: Bool { InterfaceLanguage.current == .english }
  func t(_ a: String, _ b: String) -> String { en ? b : a }
  func send(_ type: String, _ payload: [String: Any] = [:]) {
    var msg = payload
    msg["type"] = type
    guard let data = try? JSONSerialization.data(withJSONObject: msg),
      let s = String(data: data, encoding: .utf8)
    else { return }
    web?.evaluateJavaScript("void receive(" + s + ")", completionHandler: nil)
  }
  func folder() throws -> URL {
    let dir = root.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }
  func show(_ entry: Entry, studio: pid_t?) {
    if let studio { lastStudioPID = studio }
    if window != nil {
      present()
      route(entry)
      return
    }
    let cfg = WKWebViewConfiguration()
    cfg.setURLSchemeHandler(LocalContent(root), forURLScheme: "match")
    cfg.userContentController.add(self, name: "host")
    web = WKWebView(frame: .zero, configuration: cfg)
    window = PandaKitWindow(size: NSSize(width: 1150, height: 810),
                            minimum: NSSize(width: 480, height: 360))
    let container = NSView(frame: window.contentView!.bounds)
    window.configurePreviewScroll(web)
    window.contentView = container
    for view in [web as NSView, landing] {
      view.frame = container.bounds
      view.autoresizingMask = [.width, .height]
      container.addSubview(view)
    }
    landing.isHidden = true
    landing.select = { [weak self] url in self?.route(.source(url, self?.landingPID, self?.landingIdentity)) }
    landing.resume = { [weak self] in self?.hideLanding() }
    window.delegate = self
    window.title = t("对象配色", "Object Color Match")
    window.positionOnOpen(maximized: true)
    importing = entry.isImport
    updateTitle()
    loadPage()
    if case .importHome(let pid, let identity) = entry {
      pendingEntry = nil
      showLanding(from: pid, identity: identity)
    } else {
      pendingEntry = entry
    }
    present()
  }
  func updateTitle() {
    window?.title = "PandaKit · " + (importing ? t("导入并配色", "Import and Match Colors") : t("对象配色", "Object Color Match"))
  }
  func loadPage() {
    ready = false
    let entry = importing ? "import" : "object"
    web.load(URLRequest(url: URL(string: "match://app/import.html?entry=" + entry)!))
  }
  private func showLanding(from pid: pid_t?, identity: String?) {
    guard !saving else { return }
    landingPID = pid
    let target = pid.flatMap { caller in
      StudioProject.running(lastActive: caller, all: true, forImport: true).first(where: { $0.pid == caller && (identity == nil || $0.identity == identity) })
    }
    landingIdentity = identity ?? target?.identity
    landing.configure(english: en, project: target.map(colors.title) ?? (pid == nil ? colors.target.map(colors.title) : nil),
                      canResume: importing ? colors.model != nil : project != nil)
    web.isHidden = true
    landing.isHidden = false
    window.title = t("PandaKit · 导入并配色", "PandaKit · Import and Match Colors")
  }
  private func hideLanding() {
    landing.isHidden = true
    web.isHidden = false
    landingPID = nil
    window.title = "PandaKit · " + (importing ? t("导入并配色", "Import and Match Colors") : t("对象配色", "Object Color Match"))
  }
  func refreshLanguage() {
    guard window != nil else { return }
    updateTitle()
    if !landing.isHidden { showLanding(from: landingPID, identity: landingIdentity) }
    if ready { send("language", ["en": en]) }
  }
  @objc func importMenu() { route(.importHome(lastStudioPID)) }
  @objc func editMenu() { route(.edit(nil)) }
  @objc func projectMenu() { route(.projectPanel) }
  func route(_ entry: Entry) {
    if let picker = window?.attachedSheet as? NSOpenPanel {
      picker.cancel(nil)
    } else if window?.attachedSheet != nil {
      present()
      return
    }
    if !ready {
      pendingEntry = entry
      return
    }
    if case .importHome(let pid, let identity) = entry {
      showLanding(from: pid, identity: identity)
      present()
      return
    }
    if !landing.isHidden { hideLanding() }
    if importing != entry.isImport {
      guard canLeave() else { return }
      ticket = UUID()
      colors.modelKey = UUID()
      colors.groupKey = UUID()
      colors.paletteKey = UUID()
      colors = ColorWorkspace(self)
      importing = entry.isImport
      project = nil
      objects = []
      selectedIDs = []
      lastWritten = nil
      pendingEntry = entry
      updateTitle()
      loadPage()
      return
    }
    present()
    switch entry {
    case .importHome: break
    case .source(let url, let pid, let id):
      guard canLeave() else { return }
      if colors.choice != ModelEngine.current {
        colors = ColorWorkspace(self)
        colors.start()
      }
      colors.load(url, from: pid, identity: id)
    case .edit(let target): useStudio(target)
    case .project(let u):
      if canLeave() {
        load(u)
      }
    case .projectPanel: openPanel()
    }
  }
  func openInNewStudio(_ url: URL) {
      let host = lastStudioPID.flatMap { NSRunningApplication(processIdentifier: $0) }
      let preferred = isStudio(host) ? host?.bundleURL : nil
      guard let app = preferred ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.bambulab.bambu-studio")
      else { return }
      let config = NSWorkspace.OpenConfiguration()
      config.createsNewApplicationInstance = true
      NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config) { _, err in
        if let err = err {
          DispatchQueue.main.async { self.send("error", ["message": err.localizedDescription]) }
        }
      }
  }
  func present() {
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool { canLeave() }
  func windowWillClose(_ note: Notification) {
    shutdown()
  }
  func shutdown() {
    canvasLookup?.cancel()
    web?.configuration.userContentController.removeScriptMessageHandler(forName: "host")
    ticket = UUID()
    colors.modelKey = UUID()
    colors.groupKey = UUID()
    colors.paletteKey = UUID()
    colors = ColorWorkspace(self)
    ready = false
    pendingEntry = nil
    project = nil
    objects = []
    selectedIDs = []
    lastWritten = nil
    web = nil
    window = nil
    let previous = root
    root = files.temporaryDirectory.appendingPathComponent("bambu-object-color-" + UUID().uuidString)
    queue.async { try? files.removeItem(at: previous) }
  }
  func cleanUpOnQuit() {
    colors.cancelRead()
    try? files.removeItem(at: root)
  }
  func canLeave(clearChanges: Bool = true) -> Bool {
    if saving { return false }
    guard dirty || drafting || pausedDraft else { return true }
    let a = NSAlert()
    a.messageText = t("放弃还没保存的配色？", "Discard unsaved color changes?")
    a.addButton(withTitle: t("继续编辑", "Keep editing"))
    a.addButton(withTitle: t("放弃更改", "Discard"))
    if a.runModal() == .alertSecondButtonReturn {
      if clearChanges {
        dirty = false
        drafting = false
        pausedDraft = false
      }
      return true
    }
    return false
  }
  @objc func openPanel() {
    guard !saving else { return }
    let p = NSOpenPanel()
    p.allowedContentTypes = [UTType(filenameExtension: "3mf")!]
    p.title = t("打开已保存的 Bambu 项目", "Open a saved Bambu project")
    p.beginSheetModal(for: window) { r in
      if r == .OK, let u = p.url, self.canLeave() {
        self.load(u)
      }
    }
  }
  @objc func activeApp(_ note: Notification) {
    if let active = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      isStudio(active)
    {
      lastStudioPID = active.processIdentifier
      if ready && importing && !saving { colors.list() }
    }
  }
  func useStudio(_ selected: EditTarget? = nil) {
    let live: [StudioProject]
    if let target = selected {
      live = StudioProject.running(lastActive: target.pid, all: true).filter {
        $0.pid == target.pid && $0.identity == target.projectIdentity
      }
    } else {
      live = StudioProject.running(lastActive: lastStudioPID)
    }
    guard let p = live.first, let src = p.origin, src.pathExtension.lowercased() == "3mf",
      files.fileExists(atPath: src.path)
    else {
      present()
      if selected != nil {
        let alert = NSAlert()
        alert.messageText = t("请先保存并选中目标项目", "Save and select the target project")
        alert.informativeText = t("在 Studio 将当前项目保存为可编辑的 3MF，然后选中模型，再次打开「调整所选对象配色」。",
                                  "Save the current Studio project as an editable 3MF, select the model and open Recolor Selected Object again.")
        alert.beginSheetModal(for: window)
      } else { openPanel() }
      return
    }
    guard canLeave() else { return }
    let target = selected ?? EditTarget.capture(pid: p.pid, projectIdentity: p.identity)
    present()
    load(src, target: target)
  }
  func load(_ u: URL, target: EditTarget? = nil) {
    canvasLookup?.cancel()
    let key = UUID()
    ticket = key
    colors = ColorWorkspace(self)
    project = u
    projectPath = u.standardizedFileURL.path
    pendingObjectReload = nil
    let live = StudioProjectReload.matches(u)
    objectTarget = target ?? (live.count == 1 ? EditTarget(pid: live[0].pid, projectIdentity: live[0].identity, names: []) : nil)
    selectedIDs = []
    lastWritten = nil
    dirty = false
    objects = []
    send("objectProject", ["name": u.lastPathComponent, "path": projectPath])
    let choice = colors.choice
    queue.async {
      do {
        let out = try self.folder()
        try Engine(choice).perform(["list", u.path, out.path])
        let catalog = try json(out.appendingPathComponent("catalog.json")) as? [String: Any] ?? [:]
        DispatchQueue.main.async {
          guard self.ticket == key else { return }
          self.objects = catalog["objects"] as? [[String: Any]] ?? []
          self.resolveObjects(target: target, key: key)
        }
      } catch {
        DispatchQueue.main.async {
          if self.ticket == key {
            self.send("error", ["channel": "model", "message": error.localizedDescription])
            if error is MissingBlender { self.showDependencies?() }
          }
        }
      }
    }
  }
  private func resolveObjects(target: EditTarget?, key: UUID) {
    send("objects", ["objects": objects.map { $0.filter { ["id", "name", "instances", "thumbnail"].contains($0.key) } }])
    guard !objects.isEmpty else { return }

    guard let target else {
      if objects.count == 1, let id = objects[0]["id"] as? String { selectObjects([id]) }
      else { send("chooseProjectObjects") }
      return
    }
    let ids = target.matchedIDs(in: objects)
    let cells = target.nameCells ?? []
    guard ids.isEmpty, cells.contains(where: { $0 != nil }) || !target.hasReportedSelection,
          let studioWindow = StudioWindow.visible(for: target.pid) else {
      send("chooseProjectObjects", ["ids": ids])
      return
    }
    canvasLookup = Task { @MainActor in
      var rows = target.selectedRows ?? []
      var resolved = ids
      if cells.contains(where: { $0 != nil }), rows.count == cells.count {
        let live = EditTarget.capture(pid: target.pid, projectIdentity: target.projectIdentity)
        guard live.nameCells == cells && live.selectedRows == rows else {
          if !Task.isCancelled, self.ticket == key { self.send("chooseProjectObjects") }
          return
        }
        let labels = await CanvasSelection.readNameCells(cells, pid: target.pid, windowID: studioWindow.id)
        for i in rows.indices { rows[i].formUnion(labels[i]) }
        resolved = EditTarget(pid: target.pid, projectIdentity: target.projectIdentity, names: [], selectedRows: rows)
          .matchedIDs(in: self.objects)
      }
      // Keep all alternatives when verifying a single caption. It cannot identify a multi-selection.
      if resolved.isEmpty, rows.count <= 1, !Task.isCancelled, self.ticket == key {
        let caption = await CanvasSelection.read(pid: target.pid, windowID: studioWindow.id)
        if !caption.isEmpty {
          resolved = EditTarget(pid: target.pid, projectIdentity: target.projectIdentity,
                                names: caption.union(rows.first ?? []))
            .matchedIDs(in: self.objects)
        }
      }
      guard !Task.isCancelled, self.ticket == key else { return }
      self.send("chooseProjectObjects", ["ids": resolved])
    }
  }
  func selectObjects(_ ids: [String], saved: URL? = nil, applied: Bool = false) {
    let wanted = Set(ids)
    let ordered = objects.compactMap { $0["id"] as? String }.filter(wanted.contains)
    guard !saving, let src = project, !ordered.isEmpty, ordered.count == wanted.count else { return }
    ticket = UUID()
    selectedIDs = ordered
    dirty = false
    lastWritten = saved
    colors = ColorWorkspace(self, choice: colors.choice)
    colors.loadObjects(src, ids: ordered, saved: saved, applied: applied)
  }
  func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
    guard let msg = m.body as? [String: Any], let action = msg["action"] as? String else { return }
    guard m.webView === web, let url = m.frameInfo.request.url, url.lastPathComponent == "import.html",
          url.query == (importing ? "entry=import" : "entry=object") else { return }
    switch action {
    case "ready":
      ready = true
      send("language", ["en": en])
      if importing { colors.start() }
      let entry = pendingEntry
      pendingEntry = nil
      if let entry { route(entry) }
    case "importMode": importMenu()
    case "editMode": route(.edit(nil))
    case "refineResult":
      if importing, let u = colors.result { route(.project(u)) }
    case "open": route(.projectPanel)
    case "current": route(.edit(nil))
    case "choosingProjectObjects": canvasLookup?.cancel()
    case "select":
      guard !importing, project != nil, msg["projectPath"] as? String == projectPath else { return }
      let ids = msg["ids"] as? [String] ?? (msg["id"] as? String).map { [$0] } ?? []
      if !ids.isEmpty, canLeave() {
        selectObjects(ids)
      } else {
        send("selection", ["ids": selectedIDs])
      }
    case "drafting":
      drafting = msg["value"] as? Bool ?? false
      pausedDraft = msg["paused"] as? Bool ?? false
    case "dirty": dirty = msg["value"] as? Bool ?? false
    case "reloadObjectProject":
      guard !importing, let project, !selectedIDs.isEmpty,
            msg["projectPath"] as? String == projectPath,
            canLeave(clearChanges: false) else { return }
      colors.loadObjects(project, ids: selectedIDs, saved: nil, reloading: true)
    case "retryObjectReload": colors.retryObjectReload()
    case "reopen", "openResult":
      if let url = lastWritten { openInNewStudio(url) }
    default: colors.handle(action, msg)
    }
  }
}
