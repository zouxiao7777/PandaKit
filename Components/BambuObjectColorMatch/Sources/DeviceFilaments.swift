import AppKit

enum DeviceFilaments {
  static func studio() throws -> URL {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.bambulab.bambu-studio") else {
      throw Failure("请先安装 Bambu Studio。 / Install Bambu Studio first.")
    }
    return url
  }

  static func read(_ printer: [String: Any], into dir: URL) throws -> (URL, URL, URL, [String: Any]) {
    let host = try studio()
    let request = dir.appendingPathComponent("printer.json"), response = dir.appendingPathComponent("report.json")
    try JSONSerialization.data(withJSONObject: printer).write(to: request)
    let helper = Bundle.main.resourceURL!.appendingPathComponent("Engine/device-reader")
    do {
      _ = try run(helper, [host.appendingPathComponent("Contents/Resources").path, request.path, response.path])
    } catch { throw Failure("读取设备超时或连接中断，请刷新。 / Printer query timed out or disconnected. Refresh to retry.") }
    guard let data = try json(response) as? [String: Any] else { throw Failure("设备状态无效 / Invalid device report") }
    switch data["error"] as? String {
    case "plugin": throw Failure("请在 Studio 安装或更新官方网络插件。 / Install or update Studio’s networking plug-in.")
    case "login": throw Failure("Studio 网络插件未获得设备访问权限。 / Studio’s networking plug-in could not authorize device access.")
    case .some: throw Failure("未收到该打印机的实时耗材状态，请检查连接后重试。 / No live filament report from this printer. Check the connection and retry.")
    case nil: return (request, response, host, data)
    }
  }
}
