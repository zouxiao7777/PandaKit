import AppKit
import UniformTypeIdentifiers

var modelExtensions: [String] { ModelEngine.current.formats }

extension Engine {
  func match(_ args: [String], cancellation: BlenderCancellation? = nil) throws {
    _ = try run(python, [scripts.appendingPathComponent("match.py").path] + args, cancellation: cancellation)
  }

  func readModel(_ source: URL, _ out: URL, cancellation: BlenderCancellation) throws {
    var input = source
    let ext = source.pathExtension.lowercased()
    if ["3mf", "amf"].contains(ext) {
      _ = try run(
        python, [scripts.appendingPathComponent("container_model.py").path, source.path, out.path], cancellation: cancellation)
      return
    }
    guard let blender else {
      guard ModelEngine.commonFormats.contains(ext) else {
        throw Failure("此格式需要 Blender 引擎。 / Select the Blender engine for this format.")
      }
      _ = try run(python, [scripts.appendingPathComponent("builtin_model.py").path, source.path, out.path], cancellation: cancellation)
      return
    }
    if ["step", "stp"].contains(ext) {
      let runtime = files.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Application Support/ObjectColorMatch/step/bin/python")
      guard files.isExecutableFile(atPath: runtime.path) else {
        throw Failure("请安装 STEP 组件（见 README） / Install the STEP runtime described in the README.")
      }
      input = out.appendingPathComponent(source.deletingPathExtension().lastPathComponent + ".glb")
      _ = try run(
        runtime, [scripts.appendingPathComponent("step_model.py").path, source.path, input.path])
    }
    _ = try run(
      blender,
      [
        "--background", "--factory-startup", "--disable-autoexec", "--python-exit-code", "1",
        "--python", scripts.appendingPathComponent("read_model.py").path, "--", input.path,
        out.path,
      ] + (["step", "stp"].contains(ext) ? ["--cad-z-up"] : []), cancellation: cancellation)
  }
}

final class ColorWorkspace {
  private var activeRead: BlenderCancellation?
  func cancelRead() { activeRead?.cancel() }
  let choice: ModelEngine
  unowned let app: ColorEditorWindow
  init(_ app: ColorEditorWindow, choice: ModelEngine = .current) {
    self.app = app
    self.choice = choice
  }
  var model: URL?, mesh: URL?, groups: URL?, palette: URL?, paletteSource: URL?, result: URL?
  var projects = [StudioProject](), target: StudioProject?
  var lastInsertion: Insertion?
  var lastDeliveryConfirmed = false
  var modelKey = UUID(), groupKey = UUID(), paletteKey = UUID()
  func send(_ type: String, _ data: [String: Any] = [:]) {
    guard app.colors === self else { return }
    app.send(type, data)
  }
  func error(_ err: Error, _ channel: String) {
    guard app.colors === self else { return }
    var payload = ["message": err.localizedDescription, "channel": channel]
    if channel == "export", err is ProjectChangedOnDisk { payload["code"] = "projectChanged" }
    send("error", payload)
    if err is MissingBlender { app.showDependencies?() }
  }
  private var devices = [[String: Any]]()
  private var discovering = false
  private var callerPID: pid_t?
  private var boundID: String?
  private var followsTarget = true
  private var followsBeforeAutoMix: Bool?
  private var mixRequest = 0
  private struct PaletteCheckpoint {
    let url: URL
    let follows: Bool
    let followsBeforeMix: Bool?
  }
  private var undoPalettes = [String: PaletteCheckpoint]()
  private var paletteProject: String?
  private var paletteDate: Date?

  func title(_ project: StudioProject) -> String {
    title(project, saved: project.savedToDisk)
  }
  private func title(_ project: StudioProject, saved: Bool) -> String {
    if project.origin == nil { return app.t("未命名", "Untitled") + "* · \(project.pid)" }
    return project.title + (saved ? "" : "*")
  }

  func list() {
    projects = StudioProject.running(lastActive: app.lastStudioPID, all: true, forImport: true)
    target = StudioProject.destination(in: projects, pid: callerPID, identity: boundID, previous: target)
    if let target {
      callerPID = target.pid
      boundID = target.identity
    }
    send("projects", ["targetID": target?.identity ?? "", "targetName": target.map(title) ?? "",
                      "items": projects.map { project -> [String: Any] in
                        let saved = project.savedToDisk
                        return ["id": project.identity, "name": title(project, saved: saved), "pid": project.pid,
                                "fileName": project.origin?.lastPathComponent ?? "",
                                "path": project.origin?.path ?? "",
                                "saved": saved]
                      }])
  }

  private func useTargetPalette() {
    followsTarget = true
    if let p = target, let source = p.config {
      loadPalette(source, title: title(p), studio: p)
    } else if callerPID != nil || target != nil {
      paletteKey = UUID()
      palette = nil
      result = nil
      paletteSource = nil
      send("paletteUnavailable")
    } else {
      defaultPalette()
    }
  }

  func retryMissingPalette() {
    guard followsTarget, paletteSource == nil, callerPID != nil else { return }
    list()
    if target?.config != nil { useTargetPalette() }
  }

  func start() {
    callerPID = app.lastStudioPID
    list()
    useTargetPalette()
  }
  func panel(_ extensions: [String], _ title: String, _ action: @escaping (URL) -> Void) {
    let dialog = NSOpenPanel()
    dialog.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
    dialog.title = title
    dialog.beginSheetModal(for: app.window) { if $0 == .OK, let url = dialog.url { action(url) } }
  }
  func load(_ url: URL, from pid: pid_t? = nil, identity: String? = nil) {
    cancelRead()
    let cancellation = BlenderCancellation()
    activeRead = cancellation
    undoPalettes.removeAll()
    if let pid {
      callerPID = pid
      boundID = identity
      list()
      useTargetPalette()
    }
    let key = UUID()
    modelKey = key
    groupKey = UUID()
    model = url
    lastInsertion = nil
    mesh = nil
    groups = nil
    result = nil
    send("reading", ["name": url.lastPathComponent, "path": url.standardizedFileURL.path])
    app.queue.async {
      do {
        if url.pathExtension.lowercased() == "3mf",
          (try? run(
            URL(fileURLWithPath: "/usr/bin/unzip"),
            ["-Z1", url.path, "Metadata/project_settings.config"])) != nil
        {
          if (try? run(
            URL(fileURLWithPath: "/usr/bin/unzip"), ["-Z1", url.path, "Metadata/color_match.json"]))
            != nil,
            let recovered = try? self.recover(url)
          {
            DispatchQueue.main.async {
              guard self.modelKey == key, self.app.importing else { return }
              self.mesh = recovered.mesh
              self.groups = recovered.groups
              var message = recovered.message
              if pid == nil {
                self.paletteKey = UUID()
                self.followsBeforeAutoMix = nil
                self.followsTarget = false
                self.palette = recovered.palette
                self.paletteSource = url
                self.send("palette", ["id": recovered.palette.lastPathComponent,
                                      "name": url.deletingPathExtension().lastPathComponent, "items": recovered.slots])
              } else if let current = self.palette,
                        let slots = try? json(current.appendingPathComponent("palette.json")) as? NSArray,
                        let original = recovered.slots as? NSArray, slots.isEqual(original) {
                // An identical palette can reuse the saved assignments.
              } else {
                message.removeValue(forKey: "mapping")
              }
              self.send("mesh", ["id": recovered.mesh.lastPathComponent, "info": recovered.info])
              self.send("groups", message)
            }
          } else {
            DispatchQueue.main.async {
              if self.modelKey == key && self.app.importing { self.app.route(.project(url)) }
            }
          }
          return
        }
        let dir = try self.app.folder()
        try Engine(self.choice).readModel(url, dir, cancellation: cancellation)
        let info = try json(dir.appendingPathComponent("mesh.json"))
        DispatchQueue.main.async {
          guard self.modelKey == key, self.app.importing else { return }
          self.mesh = dir
          self.send("mesh", ["id": dir.lastPathComponent, "info": info])
          self.simplify(4, smooth: 5, gap: 0)
        }
      } catch {
        DispatchQueue.main.async { if self.modelKey == key { self.error(error, "model") } }
      }
    }
  }
  func loadObjects(_ project: URL, ids: [String], saved: URL?, applied: Bool = false, reloading: Bool = false) {
    model = project
    followsTarget = false
    if reloading {
      app.saving = true
      send("reloadingObject")
    } else {
      send("selection", ["ids": ids])
      send("reading")
    }
    app.queue.async {
      do {
        let selection = try JSONEncoder().encode(ids)
        let loaded = try self.recover(project, objectID: String(decoding: selection, as: UTF8.self))
        var refreshedCatalog: [[String: Any]]?
        if reloading {
          let out = try self.app.folder()
          try Engine(self.choice).perform(["list", loaded.mesh.appendingPathComponent("source.3mf").path, out.path])
          let catalog = try json(out.appendingPathComponent("catalog.json")) as? [String: Any]
          refreshedCatalog = catalog?["objects"] as? [[String: Any]]
        }
        let catalog = refreshedCatalog
        DispatchQueue.main.async {
          guard self.app.colors === self else { return }
          if reloading {
            self.app.saving = false
            self.app.dirty = false
            self.app.drafting = false
            self.app.pausedDraft = false
            self.app.lastWritten = nil
            self.app.pendingObjectReload = nil
            self.undoPalettes.removeAll()
            self.send("reading")
            if let catalog {
              self.app.objects = catalog
              self.send("objects", ["objects": catalog.map { $0.filter { ["id", "name", "instances", "thumbnail"].contains($0.key) } }])
            }
            self.send("selection", ["ids": ids])
          }
          self.mesh = loaded.mesh
          self.groups = loaded.groups
          self.palette = loaded.palette
          self.paletteSource = project
          self.result = saved
          self.send("palette", ["id": loaded.palette.lastPathComponent, "items": loaded.slots,
                                "name": project.deletingPathExtension().lastPathComponent, "sourceID": "object"])
          self.send("mesh", ["id": loaded.mesh.lastPathComponent, "info": loaded.info])
          var message = loaded.message
          message["savedName"] = saved?.lastPathComponent
          message["applied"] = applied
          message["pendingReload"] = self.app.pendingObjectReload != nil
          self.send("groups", message)
        }
      } catch {
        DispatchQueue.main.async {
          guard self.app.colors === self else { return }
          if reloading { self.app.saving = false }
          self.error(error, reloading ? "objectReload" : "model")
        }
      }
    }
  }

  private func recover(_ url: URL, objectID: String? = nil) throws -> (
    mesh: URL, groups: URL, palette: URL, info: Any, slots: Any, message: [String: Any]
  ) {
    let m = try app.folder()
    let g = try app.folder()
    let p = try app.folder()
    let engine = try Engine(self.choice)
    if let objectID {
      _ = try run(engine.python, [engine.scripts.appendingPathComponent("object_workspace.py").path,
                                  "prepare", url.path, objectID, m.path, g.path, p.path])
    } else {
      try engine.match(["restore", url.path, m.path, g.path])
      try engine.match(["palette", url.path, p.path])
    }
    var message = try json(g.appendingPathComponent("restore.json")) as? [String: Any] ?? [:]
    message["id"] = g.lastPathComponent
    message["mesh"] = m.lastPathComponent
    message["items"] = try json(g.appendingPathComponent("groups.json"))
    message["recovered"] = true
    return (
      m, g, p, try json(m.appendingPathComponent("mesh.json")),
      try json(p.appendingPathComponent("palette.json")), message
    )
  }
  func simplify(_ count: Int, smooth: Int, gap: Double, edits: [[String: Any]] = []) {
    guard let dir = mesh, (0...32).contains(count), (0...10).contains(smooth), (0...5).contains(gap)
    else { return }
    let key = UUID()
    groupKey = key
    let previous = groups
    let cancellation = activeRead
    result = nil
    send("grouping", ["count": count])
    app.queue.async {
      do {
        let out = try self.app.folder()
        var arguments = [
          "group", dir.path, out.path, String(count), String(smooth), String(gap),
        ]
        if let previous {
          let journal = out.appendingPathComponent("edits.json")
          try JSONSerialization.data(withJSONObject: edits).write(to: journal)
          arguments += [previous.path, journal.path]
        }
        try Engine(self.choice).match(arguments, cancellation: cancellation)
        let items = try json(out.appendingPathComponent("groups.json"))
        let stats = try json(out.appendingPathComponent("stats.json"))
        let retainedFile = out.appendingPathComponent("retained.json")
        let retained = FileManager.default.fileExists(atPath: retainedFile.path) ? try json(retainedFile) : []
        DispatchQueue.main.async {
          guard self.groupKey == key, self.app.colors === self else { return }
          self.groups = out
          self.send(
            "groups",
            [
              "mesh": dir.lastPathComponent, "id": out.lastPathComponent, "items": items,
              "stats": stats, "retained": retained, "hasBase": FileManager.default.fileExists(atPath: out.appendingPathComponent("base.bin").path),
            ])
        }
      } catch {
        DispatchQueue.main.async { if self.groupKey == key { self.error(error, "group") } }
      }
    }
  }
  func defaultPalette() {
    loadPalette(
      Bundle.main.resourceURL!.appendingPathComponent("Engine/default.config"),
      title: app.t("示例耗材 · P1S PLA", "Example filaments · P1S PLA"), menuID: "sample")
  }
  func loadPalette(_ source: URL, title: String, studio: StudioProject? = nil, menuID: String = "file") {
    paletteProject = studio?.identity
    paletteDate = modified(source)
    readPalette(source: source, title: title, menuID: studio?.identity ?? menuID) { out in
      try Engine(self.choice).match(["palette", source.path, out.path] + (try studio?.presetReader() ?? []))
    }
  }

  // The matching palette may be an AMS, a sample or a derived mix. Read the
  // project's colors independently so opening a target menu never changes it.
  private func sendTargetProjectColors(request: Int) {
    let studio = app.importing ? target : nil
    let file = [model, paletteSource].compactMap { $0 }.first { $0.pathExtension.lowercased() == "3mf" }
    let source = app.importing ? (studio == nil ? file : studio?.config) : app.project
    guard let source, let out = try? app.folder() else {
      send("targetProjectColors", ["request": request, "items": []])
      return
    }
    app.queue.async { [weak self] in
      defer { try? FileManager.default.removeItem(at: out) }
      let items: Any
      guard let self else { return }
      do {
        try Engine(self.choice).match(["palette", source.path, out.path] + (try studio?.presetReader() ?? []))
        items = try json(out.appendingPathComponent("palette.json"))
      } catch { items = [] }
      DispatchQueue.main.async {
        self.send("targetProjectColors", ["request": request, "items": items])
      }
    }
  }

  private func readPalette(source: URL?, title: String, menuID: String, build: @escaping (URL) throws -> Void) {
    let key = UUID()
    undoPalettes.removeAll()
    paletteKey = key
    followsBeforeAutoMix = nil
    palette = nil
    result = nil
    paletteSource = source
    send("readingPalette", ["name": title, "sourceID": menuID])
    app.queue.async {
      do {
        let out = try self.app.folder()
        try build(out)
        let items = try json(out.appendingPathComponent("palette.json"))
        DispatchQueue.main.async {
          guard self.paletteKey == key else { return }
          self.palette = out
          self.send("palette", ["id": out.lastPathComponent, "items": items, "name": title, "sourceID": menuID])
        }
      } catch {
        DispatchQueue.main.async { if self.paletteKey == key { self.error(error, "palette") } }
      }
    }
  }

  private func discoverPrinters() {
    guard !discovering else { return }
    discovering = true
    send("discovering")
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let (_, _, _, response) = try DeviceFilaments.read([:], into: self.app.folder())
        let devices = (response["devices"] as? [[String: Any]] ?? []).sorted {
          ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "")
        }
        DispatchQueue.main.async {
          self.discovering = false
          self.devices = devices
          self.send("devices", ["status": response["status"] ?? "", "items": devices.map {
            ["id": $0["key"] ?? "", "name": $0["name"] ?? "", "current": $0["current"] ?? false]
          }])
        }
      } catch {
        DispatchQueue.main.async {
          self.devices = []
          self.discovering = false
          self.send("devices", ["items": [], "message": error.localizedDescription])
        }
      }
    }
  }

  private func checkPalette(_ engine: Engine, _ palette: URL, _ project: StudioProject, _ request: URL) throws {
    guard let source = project.config else {
      throw Failure(app.t("请刷新当前项目的耗材。", "Refresh the project filaments."))
    }
    try engine.match(["check-target", palette.path, source.path, request.path] + project.presetReader())
  }

  struct Insertion: Equatable {
    let target: String, group: String, palette: String, slots: [Int], regions: Data, height: Double
  }
  private func rememberPalette() {
    if let palette {
      undoPalettes[palette.lastPathComponent] = PaletteCheckpoint(
        url: palette, follows: followsTarget, followsBeforeMix: followsBeforeAutoMix)
    }
  }

  private func mix(_ msg: [String: Any]) {
    guard !app.saving, let p = palette, let g = groups,
      msg["palette"] as? String == p.lastPathComponent, msg["group"] as? String == g.lastPathComponent,
      let token = msg["token"] as? Int else { return }
    mixRequest = token
    let studio = target.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.bundleURL }
      ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.bambulab.bambu-studio")
      ?? URL(fileURLWithPath: "/Applications/BambuStudio.app")
    app.queue.async {
      do {
        let out = try self.app.folder(), request = out.appendingPathComponent("request.json")
        try JSONSerialization.data(withJSONObject: msg).write(to: request)
        try Engine(self.choice).match(["mix", p.path, request.path, out.path, studio.path])
        var reply = try json(out.appendingPathComponent("mix.json")) as? [String: Any] ?? [:]
        DispatchQueue.main.async {
          guard self.mixRequest == token, self.palette == p, self.groups == g, self.app.colors === self else { return }
          if reply["changed"] as? Bool == true {
            self.palette = out
            self.result = nil
            if reply["kitAdded"] as? Bool == true || reply["filamentAdded"] as? Bool == true {
              self.followsBeforeAutoMix = nil
              self.followsTarget = false
            } else if reply["derived"] as? Bool == true {
              self.followsBeforeAutoMix = self.followsBeforeAutoMix ?? self.followsTarget
              self.followsTarget = false
            } else if let original = self.followsBeforeAutoMix {
              self.followsTarget = original
              self.followsBeforeAutoMix = nil
            } else {
              self.followsTarget = false
            }
            self.app.dirty = true
            reply["id"] = out.lastPathComponent
          }
          reply["token"] = token
          self.send("mixResult", reply)
        }
      } catch {
        DispatchQueue.main.async {
          self.send("mixResult", ["token": token, "error": error.localizedDescription])
          if self.app.colors === self, error is MissingBlender { self.app.showDependencies?() }
        }
      }
    }
  }
  // A finer grid affects the entire print. Offer it only when saving a
  // separate project and the current nozzle profile supplies its limits.
  private func fineGradientOption(_ palette: URL, mapping: [Int]) -> (button: NSButton, height: Double)? {
    guard let rows = try? json(palette.appendingPathComponent("palette.json")) as? [[String: Any]],
          mapping.contains(where: { slot in
            guard rows.indices.contains(slot - 1),
                  let gradient = rows[slot - 1]["gradient"] as? [String: Any] else { return false }
            return gradient["chain"] != nil
          }),
          let config = try? json(palette.appendingPathComponent("project.config")) as? [String: Any],
          let raw = config["min_layer_height"] as? [Any],
          let current = config["layer_height"].flatMap({ Double(String(describing: $0)) })
    else { return nil }
    let limits = raw.compactMap { Double(String(describing: $0)) }
    guard limits.count == raw.count, limits.allSatisfy({ $0 > 0 && $0.isFinite }),
          let minimum = limits.max(), current.isFinite else { return nil }
    let height = max(0.08, minimum)
    guard height < current else { return nil }
    let button = NSButton(checkboxWithTitle: app.t(
      "精细渐变（整盘层高 \(height) mm，保留首层，耗时增加）",
      "Fine gradient (\(height) mm for the plate, same first layer, longer print)"),
      target: nil, action: nil)
    button.state = .off
    button.sizeToFit()
    return (button, height)
  }

  func finish(_ msg: [String: Any], adding: Bool, openProject: Bool = false) {
    guard !app.saving, let m = mesh, let g = groups, let p = palette,
      msg["group"] as? String == g.lastPathComponent,
      msg["palette"] as? String == p.lastPathComponent,
      let mapping = msg["mapping"] as? [Int]
    else { return }
    let regions = msg["regions"] as? [[String: Any]] ?? []
    var settings: [String: Any] = [
      "mapping": mapping, "regions": regions, "limit": msg["limit"] as? Int ?? mapping.count,
    ]
    if !app.importing {
      guard let source = app.project, source == model,
            msg["projectPath"] as? String == app.projectPath else { return }
      saveObject(source, mesh: m, groups: g, palette: p, settings: settings, copy: !adding)
      return
    }
    guard let height = msg["height"] as? Double, height > 0 && height <= 10000,
          let regionKey = try? JSONSerialization.data(withJSONObject: regions, options: .sortedKeys) else { return }
    settings["height"] = height
    func write(_ destination: URL, to studio: StudioProject?) {
      let insertion = studio.map {
        Insertion(
          target: $0.identity, group: g.lastPathComponent, palette: p.lastPathComponent,
          slots: mapping, regions: regionKey, height: height)
      }
      if let insertion, self.lastInsertion == insertion {
        self.send(self.lastDeliveryConfirmed ? "sent" : "checkStudio", ["target": self.title(studio!)])
        return
      }
      self.app.saving = true
      self.send(adding ? "adding" : "saving")
      self.app.queue.async {
        do {
          let request = try self.app.folder().appendingPathComponent("settings.json")
          try JSONSerialization.data(withJSONObject: settings).write(to: request)
          let engine = try Engine(self.choice)
          var writingPalette = p
          if let studio {
            if files.fileExists(atPath: p.appendingPathComponent("printer.studio-presets").path), let source = studio.config {
              writingPalette = try self.app.folder()
              try engine.match(["palette", source.path, writingPalette.path] + studio.presetReader())
              try engine.match(["device-target", p.path, writingPalette.path, request.path])
            }
            try self.checkPalette(engine, writingPalette, studio, request)
          }
          try engine.match([
            adding ? "object" : "export", m.path, g.path, writingPalette.path, request.path, destination.path,
          ])
          if let studio {
            guard
              let current = StudioProject.running(lastActive: studio.pid, all: true, forImport: true).first(where: {
                $0.identity == studio.identity && $0.pid == studio.pid
              }),
              let running = NSRunningApplication(processIdentifier: studio.pid),
              !running.isTerminated,
              isStudio(running)
            else {
              throw Failure(
                self.app.t(
                  "目标项目已关闭或切换，请刷新项目列表。", "The target project changed. Refresh the project list."))
            }
            try self.checkPalette(engine, writingPalette, current, request)
            let delivered = try StudioImport.send(destination, to: current.pid)
            DispatchQueue.main.async {
              self.lastInsertion = insertion
              self.lastDeliveryConfirmed = delivered
              self.app.saving = false
              self.app.dirty = !delivered
              self.send(delivered ? "sent" : "checkStudio", ["target": self.title(studio)])
              running.activate(options: [])
            }
          } else {
            DispatchQueue.main.async {
              self.result = destination
              self.app.saving = false
              self.app.dirty = false
              self.app.lastWritten = destination
              self.send("saved", ["name": destination.lastPathComponent])
              if openProject { self.app.openInNewStudio(destination) }
            }
          }
        } catch {
          DispatchQueue.main.async {
            self.app.saving = false
            self.error(error, "export")
          }
        }
      }
    }
    if adding {
      list()
      guard let target, msg["targetID"] as? String == target.identity else {
        error(
          Failure(
            app.t(
              "请切到目标 Studio 项目，再返回助手核对项目名。",
              "Activate the destination Studio project, then return and check its name.")), "export"
        )
        return
      }
      do {
        let name = model?.deletingPathExtension().lastPathComponent ?? "Model"
        let filename = String(name.prefix(90))
        let file = try app.folder().appendingPathComponent(filename).appendingPathExtension("3MF")
        write(file, to: target)
      } catch { self.error(error, "export") }
      return
    }
    let dialog = NSSavePanel()
    dialog.allowedContentTypes = [UTType(filenameExtension: "3mf")!]
    dialog.nameFieldStringValue =
      (model?.deletingPathExtension().lastPathComponent ?? "Model")
      + app.t("-已配色.3mf", "-matched.3mf")
    let fine = fineGradientOption(p, mapping: mapping)
    if let fine {
      dialog.accessoryView = fine.button
    }
    dialog.beginSheetModal(for: app.window) { response in
      guard response == .OK, let dest = dialog.url else { return }
      if [self.model, self.paletteSource].compactMap({
        $0?.resolvingSymlinksInPath().standardizedFileURL
      }).contains(dest.resolvingSymlinksInPath().standardizedFileURL) {
        self.error(
          Failure(
            self.app.t("请选择新的文件名以保留来源项目。", "Choose a new filename to keep the source project.")),
          "export")
      } else {
        if let fine, fine.button.state == .on {
          settings["gradientLayerHeight"] = fine.height
        }
        write(dest, to: nil)
      }
    }
  }
  private func saveObject(_ source: URL, mesh: URL, groups: URL, palette: URL, settings: [String: Any], copy: Bool) {
    let bound = app.objectTarget
    func write(to destination: URL) {
      app.saving = true
      send("saving")
      app.queue.async {
        var pending: PendingStudioReload?
        do {
          let request = try self.app.folder().appendingPathComponent("settings.json")
          try JSONSerialization.data(withJSONObject: settings).write(to: request)
          let engine = try Engine(self.choice)
          func generate(_ url: URL) throws {
            _ = try run(engine.python, [engine.scripts.appendingPathComponent("object_workspace.py").path, copy ? "save-copy" : "save",
                                         source.path, mesh.path, groups.path, palette.path, request.path, url.path])
          }
          var reloaded: StudioProject?
          if copy {
            try generate(destination)
          } else {
            let staged = StudioProjectReload.canonical(source).deletingLastPathComponent().appendingPathComponent(".pandakit-" + UUID().uuidString + ".3mf")
            defer { try? files.removeItem(at: staged) }
            try generate(staged)
            func commit() throws { try engine.perform(["commit-staged", source.path, mesh.path, staged.path]) }
            if let studio = try StudioProjectReload.target(source, bound: bound) {
              let attempt = PendingStudioReload(project: studio, choice: self.choice, receipt: mesh.appendingPathComponent("reload.json"))
              reloaded = try StudioProjectReload.apply(source, to: studio, receipt: attempt.receipt) {
                try commit()
                pending = attempt
              }
            } else {
              try commit()
            }
          }
          let confirmed = reloaded
          DispatchQueue.main.async {
            self.app.saving = false
            self.app.dirty = false
            self.app.lastWritten = destination
            if copy {
              self.result = destination
              self.send("saved", ["name": destination.path])
            } else {
              self.app.pendingObjectReload = nil
              if let confirmed {
                self.app.objectTarget = EditTarget(pid: confirmed.pid, projectIdentity: confirmed.identity, names: [])
              }
              self.app.selectObjects(self.app.selectedIDs, saved: destination, applied: confirmed != nil)
            }
          }
        } catch {
          let written = pending
          DispatchQueue.main.async {
            self.app.saving = false
            if let written {
              self.app.pendingObjectReload = written
              self.app.selectObjects(self.app.selectedIDs, saved: source)
            } else { self.error(error, "export") }
          }
        }
      }
    }
    if copy {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [UTType(filenameExtension: "3mf")!]
      panel.directoryURL = source.deletingLastPathComponent()
      panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + app.t("-已配色.3mf", "-matched.3mf")
      panel.beginSheetModal(for: app.window) { response in
        guard response == .OK, let url = panel.url else { return }
        guard url.resolvingSymlinksInPath().standardizedFileURL != source.resolvingSymlinksInPath().standardizedFileURL else {
          self.error(Failure(self.app.t("请给项目副本选择新的文件名。", "Choose a new filename for the copy.")), "export")
          return
        }
        write(to: url)
      }
    } else {
      write(to: source)
    }
  }

  func retryObjectReload() {
    guard !app.saving, let source = app.project, let pending = app.pendingObjectReload else { return }
    app.saving = true
    send("saving")
    app.queue.async {
      do {
        let current = try pending.retry(source)
        DispatchQueue.main.async {
          self.app.saving = false
          self.app.objectTarget = EditTarget(pid: current.pid, projectIdentity: current.identity, names: [])
          self.app.pendingObjectReload = nil
          self.send("appliedObject")
        }
      } catch { DispatchQueue.main.async { self.app.saving = false; self.error(error, "export") } }
    }
  }

  func handle(_ action: String, _ msg: [String: Any]) {
    switch action {
    case "targetProjectColors":
      if let request = msg["request"] as? Int { sendTargetProjectColors(request: request) }
    case "rememberPalette":
      if let id = msg["id"] as? String, id == palette?.lastPathComponent { rememberPalette() }
    case "restoreObjectPalette":
      guard let id = msg["id"] as? String, let snapshot = undoPalettes[id] else { return }
      mixRequest += 1
      palette = snapshot.url
      followsTarget = snapshot.follows
      followsBeforeAutoMix = snapshot.followsBeforeMix
      result = nil

    case "model": app.route(.importHome(callerPID ?? target?.pid, boundID))
    case "destination":
      guard app.importing, !app.saving, !app.drafting, let id = msg["id"] as? String else { return }
      list()
      guard let project = projects.first(where: { $0.identity == id }), target?.identity != id else { return }
      if followsTarget && !app.canLeave() { return }
      callerPID = project.pid
      boundID = project.identity
      list()
      if followsTarget { useTargetPalette() }
    case "devices": discoverPrinters()
    case "device":
      if let id = msg["id"] as? String, let d = devices.first(where: { $0["key"] as? String == id }), app.canLeave() {
        followsTarget = false
        let name = d["name"] as? String ?? "AMS"
        paletteProject = nil
        readPalette(source: nil, title: name + " · AMS", menuID: "device-" + id) { out in
          let (request, report, host, _) = try DeviceFilaments.read(d, into: out)
          try Engine(self.choice).match(["device-palette", report.path, request.path, host.path, out.path])
        }
      }
    case "objectPalette":
      if !app.importing, let source = app.project, app.canLeave() {
        followsTarget = false
        loadPalette(source, title: source.deletingPathExtension().lastPathComponent, menuID: "object")
      }
    case "project":
      panel(["3mf"], app.t("选择提供耗材的项目", "Choose a project for its filaments")) { url in
        if self.app.canLeave() { self.followsTarget = false; self.loadPalette(url, title: url.lastPathComponent) }
      }
    case "live":
      if let id = msg["id"] as? String, projects.contains(where: { $0.identity == id }), app.canLeave() {
        list()
        if app.importing && target?.identity == id {
          useTargetPalette()
        } else if let other = projects.first(where: { $0.identity == id }), let source = other.config {
          followsTarget = false
          loadPalette(source, title: title(other), studio: other)
        } else {
          error(Failure(app.t("该项目的耗材尚未就绪。", "This project's filaments are unavailable.")), "source")
        }
      }
    case "default":
      if app.canLeave() { followsTarget = false; defaultPalette() }
    case "listOnly": list()
    case "list":
      list()
      let selected = followsTarget ? target : projects.first(where: { $0.identity == paletteProject })
      if let p = selected, let source = p.config {
        if palette == nil || paletteSource != source || modified(source) != paletteDate, app.canLeave() {
          loadPalette(source, title: title(p), studio: p)
        }
      } else if followsTarget, callerPID != nil { useTargetPalette() }
    case "regroup":
      if let n = msg["count"] as? Int, let s = msg["smooth"] as? Int, let g = msg["gap"] as? Double,
        !app.saving, !app.drafting, (msg["group"] as? String ?? "") == (groups?.lastPathComponent ?? "")
      {
        simplify(n, smooth: s, gap: g, edits: msg["regions"] as? [[String: Any]] ?? [])
      }
    case "mix": mix(msg)
    case "cancelMix": mixRequest = -1
    case "applyObject", "copyObject":
      if !app.importing { finish(msg, adding: action == "applyObject") }
    case "add", "export", "mixProject":
      if app.importing { finish(msg, adding: action == "add", openProject: action == "mixProject") }
    default: break
    }
  }
}

private extension StudioProject {
  var savedToDisk: Bool {
    guard let origin, origin.pathExtension.lowercased() == "3mf", files.fileExists(atPath: origin.path) else { return false }
    return !hasUnsavedChanges
  }
  func presetReader() throws -> [String] {
    guard config?.pathExtension == "studio-presets" else { return [] }
    guard let app = NSRunningApplication(processIdentifier: pid), isStudio(app), let url = app.bundleURL else {
      throw Failure("Studio 项目已关闭 / Studio project closed")
    }
    return [url.path]
  }
}
