import AppKit

/// Studio publishes preset selections for one session at a time in BambuStudio.conf.
/// Retain only the preset fields, keyed by the live backup directory and its owner.
enum SessionPresets {
  static let support = files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/BambuStudio")
  static let cache = files.temporaryDirectory.appendingPathComponent("PandaKit-Studio-Presets")
  static let sessions = files.temporaryDirectory.appendingPathComponent("bamboo_model")
  private static var watcher: DispatchSourceFileSystemObject?

  static func cacheURL(_ session: URL) -> URL {
    let lock = session.appendingPathComponent("lock.txt")
    let inode = (try? files.attributesOfItem(atPath: lock.path)[.systemFileNumber] as? NSNumber)?.stringValue ?? "unknown"
    return cache.appendingPathComponent(session.deletingLastPathComponent().lastPathComponent)
      .appendingPathComponent(session.lastPathComponent + "-" + inode).appendingPathExtension("studio-presets")
  }

  static func capture() {
    let source = support.appendingPathComponent("BambuStudio.conf")
    guard let doc = (try? json(source)) as? [String: Any],
      let app = doc["app"] as? [String: Any], let path = app["last_backup_path"] as? String,
      let presets = doc["presets"] as? [String: Any]
    else { return }
    let dir = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
    guard dir.deletingLastPathComponent().deletingLastPathComponent().path == sessions.resolvingSymlinksInPath().standardizedFileURL.path,
      let pid = Int32(contents(dir.appendingPathComponent("lock.txt")) ?? ""),
      isStudio(NSRunningApplication(processIdentifier: pid))
    else { return }
    let keys = ["machine", "process", "filaments", "filament_colors", "filament_color_types",
                "filament_color_names", "filament_colour_names", "filament_multi_colors", "filament_is_mixed", "flush_volumes_matrix", "flush_volumes_vector"]
    let selection = presets.filter { keys.contains($0.key) || $0.key.hasPrefix("filament_mixed_") }
    var snapshot: [String: Any] = ["presets": selection, "folder": app["preset_folder"] as? String ?? "default"]
    if let slots = doc["nozzle_slots"] as? [String: String] { snapshot["nozzle_slots"] = slots }
    let dest = cacheURL(dir)
    guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: .sortedKeys),
      data != (try? Data(contentsOf: dest)) else { return }
    do {
      try files.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
      try data.write(to: dest, options: .atomic)
    } catch { return }
  }

  static func observe(onChange: @escaping () -> Void = {}) {
    guard watcher == nil else { return }
    let fd = Darwin.open(support.path, O_EVTONLY)
    guard fd >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write,
                                                          queue: .main)
    source.setEventHandler { capture(); onChange() }
    source.setCancelHandler { Darwin.close(fd) }
    watcher = source
    source.resume()
    capture()
  }
}
