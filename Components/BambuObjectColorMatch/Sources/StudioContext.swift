import AppKit

let files = FileManager.default

func children(_ url: URL) -> [URL] {
  (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
}
func contents(_ url: URL) -> String? {
  try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
}
func modified(_ url: URL) -> Date {
  (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    ?? .distantPast
}
func json(_ url: URL) throws -> Any {
  try JSONSerialization.jsonObject(with: Data(contentsOf: url))
}
let studioBundleIDs = ["com.bambulab.bambu-studio", "local.pandakit.studio"]
func isStudio(_ app: NSRunningApplication?) -> Bool {
  guard let id = app?.bundleIdentifier else { return false }
  return studioBundleIDs.contains(id)
}
func studioProcesses() -> [pid_t] {
  studioBundleIDs.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
    .map(\.processIdentifier)
}

struct StudioProject {
  let config: URL?, origin: URL?, title: String, pid: pid_t, session: URL
  var hasUnsavedChanges: Bool {
    guard AXIsProcessTrusted() else {
      let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
      return windows.contains { ($0[kCGWindowOwnerPID as String] as? Int32) == pid &&
        ($0[kCGWindowName as String] as? String)?.hasPrefix("*") == true }
    }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.2)
    guard let window = axValue(app, kAXMainWindowAttribute) else { return false }
    return (axValue(window as! AXUIElement, kAXTitleAttribute) as? String)?.hasPrefix("*") == true
  }
  var identity: String {
    session.lastPathComponent + "|" + (origin?.standardizedFileURL.path ?? "")
  }
  static func destination(in projects: [StudioProject], pid: pid_t?, identity: String?, previous: StudioProject?) -> StudioProject? {
    guard let pid else { return projects.first }
    let matches = projects.filter { project in
      guard project.pid == pid else { return false }
      if identity == nil || identity == project.identity { return true }
      // First save changes the identity of an untitled project in the same Studio session.
      return previous?.identity == identity && previous?.origin == nil && previous?.session == project.session
    }
    return matches.count == 1 ? matches[0] : nil
  }
  static func running(lastActive: pid_t?, all: Bool = false, forImport: Bool = false, metadataOnly: Bool = false) -> [StudioProject] {
    if forImport { SessionPresets.capture() }
    let ids = Set(studioProcesses())
    let windows =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let visible = windows.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
      .compactMap { $0[kCGWindowOwnerPID as String] as? Int32 }.first(where: ids.contains)
    let front = [active, lastActive, visible].compactMap { $0 }.first(where: ids.contains)
    var list = [StudioProject]()
    for day in children(files.temporaryDirectory.appendingPathComponent("bamboo_model")) {
      for dir in children(day) {
        guard let pid = Int32(contents(dir.appendingPathComponent("lock.txt")) ?? ""),
          ids.contains(pid)
        else { continue }
        let origin = contents(dir.appendingPathComponent("origin.txt")).flatMap {
          $0.isEmpty ? nil : URL(fileURLWithPath: $0)
        }
        let name = origin?.deletingPathExtension().lastPathComponent ?? "Studio · \(pid)"
        if metadataOnly {
          list.append(StudioProject(config: nil, origin: origin, title: name, pid: pid, session: dir))
          continue
        }
        let snapshots = ["Metadata/project_settings.config", "_temp_1.config", "_temp_3.config"].map { dir.appendingPathComponent($0) }
          .sorted { modified($0) > modified($1) }
        var config: URL?
        if let snapshot = snapshots.first(where: {
          // Studio also uses _temp_1 for individual embedded presets.
          guard let cfg = (try? json($0)) as? [String: Any] else { return false }
          return cfg["filament_colour"] is [String] && cfg["printable_area"] is [String]
        }) {
          config = snapshot
        } else if let source = origin, source.pathExtension.lowercased() == "3mf",
          files.fileExists(atPath: source.path)
        {
          config = source
        } else if forImport {
          config = nil
        } else {
          continue
        }
        var project = StudioProject(config: config, origin: origin, title: name, pid: pid, session: dir)
        if forImport {
          let cached = SessionPresets.cacheURL(dir)
          if files.fileExists(atPath: cached.path), modified(cached) > (config.map(modified) ?? .distantPast),
             origin?.pathExtension.lowercased() != "3mf" || project.hasUnsavedChanges {
            project = StudioProject(config: cached, origin: origin, title: name, pid: pid, session: dir)
          }
        }
        list.append(project)
      }
    }
    if !all {
      if let front { list = list.filter { $0.pid == front } }
      else if ids.count > 1 { return [] }
    }
    return list.sorted { a, b in
      if (a.pid == front) != (b.pid == front) { return a.pid == front }
      return modified(a.config ?? a.session) > modified(b.config ?? b.session)
    }
  }
}
// The official wx object tree can expose a selected row to macOS Accessibility.
// Only use names from selected rows; ambiguous names require a visible choice.
func axValue(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
  var result: CFTypeRef?
  return AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success ? result : nil
}
private func selectedObjectRows(in window: AXUIElement) -> (outline: AXUIElement, rows: [AXUIElement])? {
  var pending = [window], index = 0
  let deadline = Date().addingTimeInterval(1.2)
  while index < pending.count, index < 3000, Date() < deadline {
    let node = pending[index]
    index += 1
    if axValue(node, kAXRoleAttribute) as? String == kAXOutlineRole {
      if let selected = axValue(node, kAXSelectedRowsAttribute) as? [AXUIElement], !selected.isEmpty {
        return (node, selected)
      }
    } else if let children = axValue(node, kAXChildrenAttribute) as? [AXUIElement] {
      pending.append(contentsOf: children)
    }
  }
  return nil
}

private func axFrame(_ node: AXUIElement) -> CGRect? {
  guard let pos = axValue(node, kAXPositionAttribute), CFGetTypeID(pos) == AXValueGetTypeID(),
        let size = axValue(node, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
  var origin = CGPoint.zero, dimensions = CGSize.zero
  guard AXValueGetValue(pos as! AXValue, .cgPoint, &origin),
        AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
  return CGRect(origin: origin, size: dimensions)
}

struct EditTarget: Codable {
  let pid: pid_t
  let projectIdentity: String?
  let names: Set<String>
  var selectedRows: [Set<String>]? = nil
  // Window-relative name cell bounds are local UI state, never taken from an incoming URL.
  var nameCells: [CGRect?]? = nil
  private enum CodingKeys: String, CodingKey { case pid, projectIdentity, names, selectedRows }

  static func capture(pid: pid_t, projectIdentity: String?) -> EditTarget {
    var target = EditTarget(pid: pid, projectIdentity: projectIdentity, names: [])
    guard AXIsProcessTrusted() else { return target }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.15)
    guard let focused = axValue(app, kAXFocusedWindowAttribute) ?? axValue(app, kAXMainWindowAttribute) else { return target }
    let window = focused as! AXUIElement
    guard let (outline, selectedRows) = selectedObjectRows(in: window) else { return target }
    let origin = axFrame(window)?.origin
    let scroll = axValue(outline, kAXParentAttribute).map { $0 as! AXUIElement }
    let viewport = scroll.flatMap(axFrame)
    let visibleRows = Set(axValue(outline, kAXVisibleRowsAttribute) as? [AXUIElement] ?? [])
    var labels = [Set<String>](), frames = [CGRect?]()
    var seen = Set<AXUIElement>()
    for selected in selectedRows {
      var row = selected
      // The Studio outline nests objects under plates, and parts/instances under objects.
      while (axValue(row, kAXDisclosureLevelAttribute) as? Int ?? 1) > 1,
            let parent = axValue(row, kAXDisclosedByRowAttribute) {
        row = parent as! AXUIElement
      }
      guard seen.insert(row).inserted else { continue }
      guard (axValue(row, kAXDisclosureLevelAttribute) as? Int ?? 1) == 1 else { continue }

      // Studio's first outline column is the object name. Other columns include numeric filament IDs.
      let first = (axValue(row, kAXChildrenAttribute) as? [AXUIElement])?.first
      let cell = first.flatMap { node -> AXUIElement? in
        guard axValue(node, kAXRoleAttribute) as? String == kAXGroupRole else { return node }
        return (axValue(node, kAXChildrenAttribute) as? [AXUIElement])?.first {
          [kAXTextFieldRole, kAXStaticTextRole].contains(axValue($0, kAXRoleAttribute) as? String ?? "")
        }
      }
      let texts = [row, cell].compactMap { $0 }.flatMap { node in
        [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].compactMap { axValue(node, $0) as? String }
      }
      labels.append(Set(texts.filter { !$0.isEmpty && !$0.hasPrefix("<wxCustomRendererObject:") }))
      // Offscreen rows can overlap unrelated controls. Only capture fully visible name cells.
      if let origin, let cell, let rect = axFrame(cell), let viewport,
         visibleRows.contains(row), !rect.isEmpty, viewport.contains(rect) {
        frames.append(rect.offsetBy(dx: -origin.x, dy: -origin.y))
      } else { frames.append(nil) }
    }
    target.selectedRows = labels
    target.nameCells = frames
    return target
  }

  var hasReportedSelection: Bool { !names.isEmpty || !(selectedRows ?? []).isEmpty }

  // Each selected Studio row must resolve to exactly one catalog object.
  // OCR alternatives from a single canvas caption are treated as one row.
  func matchedIDs(in catalog: [[String: Any]]) -> [String] {
    let reported = selectedRows ?? []
    let rows = reported.isEmpty ? [names] : reported
    if rows.count == 1, rows[0].isEmpty, names.isEmpty {
      guard catalog.count == 1, let id = catalog.first?["id"] as? String else { return [] }
      return [id]
    }
    var ids = Set<String>()
    for row in rows {
      let candidates = Set(row.map { $0.filter { !$0.isWhitespace } }.filter { !$0.isEmpty })
      let matches = catalog.filter { object in
        guard let name = object["name"] as? String else { return false }
        let full = name.filter { !$0.isWhitespace }
        return candidates.contains { label in
          if label == full { return true }
          // wx may shorten the middle or end of a name in the object list.
          let parts = label.replacingOccurrences(of: "…", with: "...").components(separatedBy: "...")
          guard parts.count == 2, !parts[0].isEmpty || !parts[1].isEmpty,
                full.count > parts[0].count + parts[1].count else { return false }
          return full.hasPrefix(parts[0]) && full.hasSuffix(parts[1])
        }
      }
      guard matches.count == 1, let id = matches[0]["id"] as? String, ids.insert(id).inserted else { return [] }
    }
    return catalog.compactMap { $0["id"] as? String }.filter(ids.contains)
  }
}
