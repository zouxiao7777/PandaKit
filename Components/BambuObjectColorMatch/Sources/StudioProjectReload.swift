import AppKit

/// File > Recent Projects calls Plater::load_project in the existing frame.
/// Finder / LaunchServices opens a new Studio process for a project 3MF.
struct PendingStudioReload {
  let project: StudioProject
  var choice: ModelEngine = .current
  let receipt: URL

  func retry(_ source: URL) throws -> StudioProject {
    let check = try Engine(choice)
    func verifyFile() throws { try check.perform(["verify-reload", source.path, receipt.path]) }
    try verifyFile()
    let live = StudioProjectReload.matches(source)
    guard live.count == 1, live[0].pid == project.pid else {
      throw Failure("原项目窗口已切换或关闭 / The original Studio window changed or closed")
    }
    let current = live[0]
    if current.session != project.session {
      if let expected = try json(receipt) as? [String: String], let path = expected["path"],
         let actual = (try? json(current.session.appendingPathComponent(path))) as? [String: Any],
         actual["batch"] as? String == expected["batch"], !current.hasUnsavedChanges { return current }
      throw Failure("原 Studio 项目会话已变化，请重新选择项目。 / The original Studio session changed. Select the project again.")
    }
    return try StudioProjectReload.apply(source, to: current, receipt: receipt, commit: verifyFile)
  }
}

enum StudioProjectReload {
  static func canonical(_ url: URL) -> URL { url.resolvingSymlinksInPath().standardizedFileURL }

  static func matches(_ source: URL) -> [StudioProject] {
    StudioProject.running(lastActive: nil, all: true).filter { $0.origin.map(canonical) == canonical(source) }
  }

  static func target(_ source: URL, bound: EditTarget?) throws -> StudioProject? {
    let live = matches(source)
    if let bound {
      guard live.count == 1, live[0].pid == bound.pid, live[0].identity == bound.projectIdentity else {
        throw Failure("原 Studio 项目已切换、关闭或有多个窗口打开了同一文件。 / The original Studio project changed, closed, or is open in multiple windows.")
      }
    } else if live.count > 1 {
      throw Failure("同一项目在多个 Studio 窗口中打开。 / This project is open in multiple Studio windows.")
    }
    return live.first
  }

  private static func elements(_ node: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
    axValue(node, key) as? [AXUIElement] ?? []
  }
  private static func title(_ node: AXUIElement) -> String { axValue(node, kAXTitleAttribute) as? String ?? "" }

  private static func wait<T>(seconds: Double, _ read: () -> T?) -> T? {
    let deadline = Date().addingTimeInterval(seconds)
    repeat {
      if let result = read() { return result }
      Thread.sleep(forTimeInterval: 0.1)
    } while Date() < deadline
    return nil
  }

  static func apply(_ source: URL, to project: StudioProject, receipt: URL, commit: () throws -> Void) throws -> StudioProject {
    guard AXIsProcessTrusted() else {
      throw Failure("请在系统辅助功能中允许 PandaKit 控制当前 Studio 窗口。 / Allow PandaKit in Accessibility to update the current Studio window.")
    }
    guard let expectedRecord = try json(receipt) as? [String: String],
          let path = expectedRecord["path"], let batch = expectedRecord["batch"] else {
      throw Failure("无法验证项目配色记录 / Unable to verify the saved color record")
    }
    let app = AXUIElementCreateApplication(project.pid)
    AXUIElementSetMessagingTimeout(app, 1)
    let expected = [source.lastPathComponent, source.deletingPathExtension().lastPathComponent]
    func mainWindow() -> AXUIElement? {
      let windows = elements(app, kAXWindowsAttribute)
      let frames = windows.filter { axValue($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole && expected.contains(title($0)) }
      guard frames.count == 1, windows.allSatisfy({ axValue($0, kAXModalAttribute) as? Bool == false }),
            elements(frames[0], "AXSheets").isEmpty else { return nil }
      return frames[0]
    }
    guard let window = mainWindow() else {
      throw Failure("请先保存 Studio 中待处理的修改，并关闭项目对话框。 / Save pending Studio edits and close any project dialogs first.")
    }
    func fileItems() -> [AXUIElement] {
      guard let bar = axValue(app, kAXMenuBarAttribute) else { return [] }
      for menu in elements(bar as! AXUIElement).flatMap({ elements($0) }) {
        let items = elements(menu)
        if items.contains(where: isOpen) { return items }
      }
      return []
    }
    func isOpen(_ item: AXUIElement) -> Bool {
      (axValue(item, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "o" &&
        (axValue(item, kAXMenuItemCmdModifiersAttribute) as? Int) == 0
    }
    func recentItem() -> AXUIElement? {
      for item in fileItems().flatMap({ elements($0) }).flatMap({ elements($0) }) {
        let parts = title(item).split(separator: " ", maxSplits: 1)
        guard parts.count == 2, Int(parts[0]) != nil, parts[1].hasPrefix("/"),
              canonical(URL(fileURLWithPath: String(parts[1]))) == canonical(source),
              axValue(item, kAXEnabledAttribute) as? Bool == true else { continue }
        return item
      }
      return nil
    }
    guard recentItem() != nil, let open = fileItems().first(where: isOpen),
          axValue(open, kAXEnabledAttribute) as? Bool == true else {
      throw Failure("Studio 的文件菜单未提供当前项目路径，请使用「另存项目副本」。 / Studio's File menu does not list this project. Save a project copy instead.")
    }
    // Hold the project's native modal file panel during the disk commit. Studio
    // performs its own unsaved-change check before allowing this panel to appear.
    func openPanel() -> AXUIElement? {
      elements(app, kAXWindowsAttribute).first { axValue($0, kAXIdentifierAttribute) as? String == "open-panel" }
    }
    func cancel(_ panel: AXUIElement) -> Bool {
      // AppKit's out-of-process NSOpenPanel places CancelButton under its
      // navigation group and may omit AXCancelButton on the window itself.
      let controls = elements(panel).flatMap { [$0] + elements($0) }
      guard let cancel = controls.first(where: { axValue($0, kAXIdentifierAttribute) as? String == "CancelButton" }) else { return false }
      return AXUIElementPerformAction(cancel, kAXPressAction as CFString) == .success
    }
    guard mainWindow() == window, AXUIElementPerformAction(open, kAXPressAction as CFString) == .success,
          let panel = wait(seconds: 4, openPanel) else {
      throw Failure("Studio 正在等待处理修改或对话框。 / Studio is waiting for a pending edit or dialog.")
    }
    var dismissed = false
    defer { if !dismissed, openPanel() == panel { _ = cancel(panel) } }
    let bound = EditTarget(pid: project.pid, projectIdentity: project.identity, names: [])
    _ = try target(source, bound: bound)
    guard openPanel() == panel else { throw Failure("项目窗口已变化 / The project window changed") }
    try commit()
    let unconfirmed = Failure("配色已写入 3MF，Studio 尚未确认在原窗口载入。 / Colors were saved to the 3MF. Studio has not confirmed the reload in the original window.")
    guard openPanel() == panel, cancel(panel) else { throw unconfirmed }
    dismissed = true
    guard wait(seconds: 5, { mainWindow() == window ? true : nil }) != nil,
          let current = try? target(source, bound: bound), current.identity == project.identity,
          let item = recentItem(), mainWindow() == window else { throw unconfirmed }
    let action = AXUIElementPerformAction(item, kAXPressAction as CFString)
    guard action == .success || action == .cannotComplete else { throw unconfirmed }
    let loaded = wait(seconds: 90) { () -> StudioProject? in
      let live = matches(source)
      guard live.count == 1, live[0].pid == project.pid, live[0].session != project.session,
            mainWindow() == window,
            let record = (try? json(live[0].session.appendingPathComponent(path))) as? [String: Any],
            record["batch"] as? String == batch else { return nil }
      return live[0]
    }
    guard let loaded else { throw unconfirmed }
    return loaded
  }
}
