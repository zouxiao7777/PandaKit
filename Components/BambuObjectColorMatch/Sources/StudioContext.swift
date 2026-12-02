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
  static func running(lastActive: pid_t?, all: Bool = false, forImport: Bool = false) -> [StudioProject] {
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
        let name = origin?.deletingPathExtension().lastPathComponent ?? "Studio · \(pid)"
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
func selectedObjectRows(_ pid: pid_t) -> [Set<String>] {
  guard AXIsProcessTrusted() else { return [] }
  let app = AXUIElementCreateApplication(pid)
  AXUIElementSetMessagingTimeout(app, 0.15)
  guard let window = axValue(app, kAXFocusedWindowAttribute) else { return [] }
  let deadline = Date().addingTimeInterval(1.2)
  var visited = 0
  var rows = [AXUIElement: Set<String>]()
  var complete = true
  func visit(_ node: AXUIElement, _ level: Int, _ selected: AXUIElement?) {
    guard level < 24, visited < 3000, Date() < deadline else { complete = false; return }
    visited += 1
    let role = axValue(node, kAXRoleAttribute) as? String ?? ""
    let isRow = role == "AXRow" && (axValue(node, kAXSelectedAttribute) as? Bool == true)
    let on = isRow ? node : selected
    if let on {
      if rows[on] == nil { rows[on] = [] }
      for attr in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
        if let s = axValue(node, attr) as? String, !s.isEmpty { rows[on, default: []].insert(s) }
      }
    }
    let selectedRows = axValue(node, kAXSelectedRowsAttribute) as? [AXUIElement] ?? []
    if !selectedRows.isEmpty {
      for r in selectedRows { visit(r, level + 1, r) }
    } else if let children = axValue(node, kAXChildrenAttribute) as? [AXUIElement] {
      for child in children { visit(child, level + 1, on) }
    }
  }
  visit(window as! AXUIElement, 0, nil)
  return complete ? Array(rows.values) : []
}

struct EditTarget: Codable {
  let pid: pid_t
  let projectIdentity: String?
  let names: Set<String>
  var selectedRows: [Set<String>]? = nil

  var hasReportedSelection: Bool { !names.isEmpty || !(selectedRows ?? []).isEmpty }

  // Each selected Studio row must resolve to exactly one catalog object.
  // OCR alternatives from a single canvas caption are treated as one row.
  func matchedIDs(in catalog: [[String: Any]]) -> [String] {
    if !hasReportedSelection {
      guard catalog.count == 1, let id = catalog.first?["id"] as? String else { return [] }
      return [id]
    }
    let reported = selectedRows ?? []
    let rows = reported.isEmpty ? [names] : reported
    var ids = Set<String>()
    for row in rows {
      let candidates = Set(row.map { $0.filter { !$0.isWhitespace } })
      let matches = catalog.filter {
        guard let name = $0["name"] as? String else { return false }
        return candidates.contains(name.filter { !$0.isWhitespace })
      }
      guard matches.count == 1, let id = matches[0]["id"] as? String, ids.insert(id).inserted else { return [] }
    }
    return catalog.compactMap { $0["id"] as? String }.filter(ids.contains)
  }
}
