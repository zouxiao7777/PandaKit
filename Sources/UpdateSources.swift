import AppKit
import Sparkle

enum UpdateSource: String, CaseIterable {
    case automatic, github, ghProxy, ghProxyNet

    static var selected: Self {
        get { Self(rawValue: UserDefaults.standard.string(forKey: "updateDownloadSource") ?? "") ?? .automatic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "updateDownloadSource") }
    }

    var routes: [Self] { self == .automatic ? [.github, .ghProxy, .ghProxyNet] : [self] }

    func title(english: Bool) -> String {
        switch self {
        case .automatic: return english ? "Automatic (GitHub first)" : "自动（优先 GitHub）"
        case .github: return english ? "GitHub (direct)" : "GitHub 官方"
        case .ghProxy: return "gh-proxy.com"
        case .ghProxyNet: return "ghproxy.net"
        }
    }

    func url(for original: URL) -> URL {
        guard self == .ghProxy || self == .ghProxyNet, original.scheme == "https",
              let host = original.host, ["github.com", "raw.githubusercontent.com"].contains(host),
              original.path.hasPrefix("/zouxiao7777/PandaKit/") else { return original }
        let domain = self == .ghProxy ? "gh-proxy.com" : "ghproxy.net"
        return URL(string: "https://" + domain + "/" + original.absoluteString) ?? original
    }
}

// Keep Sparkle's standard views and consent flow, including the final installation prompt.
@MainActor private final class MirrorUserDriver: SPUStandardUserDriver {
    var willRetry: ((Error) -> Bool)?
    var approvedDownload: String?

    override func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        if willRetry?(error) == true { acknowledgement() }
        else { super.showUpdaterError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let enclosure = appcastItem.propertiesDictionary["enclosure"] as? [String: Any]
        let signature = enclosure?["sparkle:edSignature"] as? String
        if state.stage == .notDownloaded, let signature, approvedDownload == signature {
            reply(.install)
            return
        }
        super.showUpdateFound(with: appcastItem, state: state) { choice in
            self.approvedDownload = choice == .install ? signature : nil
            reply(choice)
        }
    }
}

@MainActor final class PandaKitUpdates: NSObject, SPUUpdaterDelegate {
    private let driver: MirrorUserDriver
    private let host: Bundle
    private var routes = ArraySlice<UpdateSource>()
    private(set) var updater: SPUUpdater!

    init(host: Bundle = .main, application: Bundle = .main) throws {
        self.host = host
        driver = MirrorUserDriver(hostBundle: host, delegate: nil)
        super.init()
        updater = SPUUpdater(hostBundle: host, applicationBundle: application, userDriver: driver, delegate: self)
        driver.willRetry = { [weak self] in self?.canRetry($0) == true }
        try updater.start()
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        guard let raw = host.object(forInfoDictionaryKey: "SUFeedURL") as? String, let original = URL(string: raw) else { return nil }
        if updater.sessionInProgress && routes.isEmpty { routes = UpdateSource.selected.routes[...] }
        let route = routes.first ?? UpdateSource.selected.routes[0]
        return route.url(for: original).absoluteString
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        if let url = item.fileURL, let route = routes.first { request.url = route.url(for: url) }
        request.timeoutInterval = 25
    }

    private func canRetry(_ error: Error) -> Bool {
        let error = error as NSError
        guard routes.count > 1 else { return false }
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        if underlying?.domain == NSURLErrorDomain && underlying?.code == NSURLErrorCancelled { return false }
        if error.domain == NSURLErrorDomain { return error.code != NSURLErrorCancelled }
        // A proxy can also return an HTML error page instead of an appcast.
        return error.domain == SUSparkleErrorDomain && [SUError.downloadError, .appcastError, .appcastParseError].contains { $0.rawValue == error.code }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        guard let error, canRetry(error) else {
            routes.removeAll()
            driver.approvedDownload = nil
            return
        }
        routes.removeFirst()
        switch updateCheck {
        case .updates: updater.checkForUpdates()
        case .updatesInBackground: updater.checkForUpdatesInBackground()
        case .updateInformation: updater.checkForUpdateInformation()
        @unknown default: routes.removeAll(); driver.approvedDownload = nil
        }
    }
}
