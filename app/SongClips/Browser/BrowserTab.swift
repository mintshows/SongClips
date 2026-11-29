import AppKit
import Observation
import WebKit

/// One site in the Post in Browser screen: a web view that keeps its page while you use the
/// other screens. All tabs share the default website data store, so logins stay between launches.
@Observable @MainActor
final class BrowserTab: NSObject, WKNavigationDelegate, WKUIDelegate {
    let site: SocialSite
    let webView: WKWebView

    private(set) var url: URL?
    private(set) var title = ""
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    /// A short message, for example after the site asked for a file.
    var notice: String?
    var errorMessage: String?

    /// The video that the tab gives to the site when the site asks for a file.
    var fileForUpload: URL?
    /// The last file that the tab gave to the site. Step 2 of the post steps is done when it
    /// is the video of the chosen clip (#168).
    var gaveFile: URL?

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var popups: [NSWindow] = []
    @ObservationIgnored private var popupObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    /// True after the user chose to stop the alerts of the page. A new page turns it off (#187).
    @ObservationIgnored private var blocksAlerts = false

    init(site: SocialSite) {
        self.site = site
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        #if DEBUG
        // Test hook: -SCBrowserPrivate YES uses an empty web store that is not saved, so a
        // capture never shows the logins of the user.
        if UserDefaults.standard.bool(forKey: "SCBrowserPrivate") { configuration.websiteDataStore = .nonPersistent() }
        #endif
        // Some sites refuse a browser without a Safari version in the user agent.
        configuration.applicationNameForUserAgent = BrowserIdentity.applicationName
        configuration.preferences.isElementFullscreenEnabled = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observations = [
            webView.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.canGoBack) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            webView.observe(\.canGoForward) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
        ]
    }

    /// True after the tab loaded a page.
    var hasPage: Bool { webView.url != nil }

    func load(_ url: URL) {
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    func loadHomeIfEmpty() {
        if !hasPage, let home = site.homeURL { load(home) }
    }

    private func sync() {
        url = webView.url
        title = webView.title ?? ""
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // MARK: WKUIDelegate

    /// The site asks for a file (its upload button). The tab gives it the clip, with no Finder
    /// dialog. A page that is not on the site, and a tab without a clip, get the normal open panel (#187).
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        if let file = UploadChoice.file(for: fileForUpload, allowsDirectories: parameters.allowsDirectories,
                                        originHost: frame.securityOrigin.host, site: site) {
            notice = "\(site.name) asked for a file. The app gave it the clip: \(file.lastPathComponent)."
            gaveFile = file
            completionHandler([file])
            return
        }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.begin { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    /// A login that opens a new window (for example "Continue with Apple") opens in a small window
    /// of its own, so the login can report back to the page. Its title shows the real host. A new
    /// window to another site opens in the default browser (#187).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = navigationAction.request.url
        switch PopupPolicy.decision(for: url) {
        case .ignore:
            return nil
        case .defaultBrowser:
            if let url { NSWorkspace.shared.open(url) }
            return nil
        case .inApp:
            break
        }
        let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 680), configuration: configuration)
        popup.uiDelegate = self
        let window = NSWindow(contentRect: popup.frame, styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = PopupPolicy.title(for: url, site: site)
        window.contentView = popup
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        popups.append(window)
        let site = site
        popupObservations[ObjectIdentifier(popup)] = popup.observe(\.url) { [weak window] popup, _ in
            MainActor.assumeIsolated { window?.title = PopupPolicy.title(for: popup.url, site: site) }
        }
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        popupObservations[ObjectIdentifier(webView)] = nil
        guard let window = popups.first(where: { $0.contentView === webView }) else { return }
        window.close()
        popups.removeAll { $0 === window }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        guard !blocksAlerts else { completionHandler(); return }
        let alert = pageAlert(message: message, host: frame.securityOrigin.host)
        alert.runModal()
        if alert.suppressionButton?.state == .on { blocksAlerts = true }
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        guard !blocksAlerts else { completionHandler(false); return }
        let alert = pageAlert(message: message, host: frame.securityOrigin.host)
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let answer = alert.runModal() == .alertFirstButtonReturn
        if alert.suppressionButton?.state == .on { blocksAlerts = true }
        completionHandler(answer)
    }

    /// An alert from a page. The title is the host of the page, so a page cannot pretend to be
    /// the site, and the user can stop more alerts from the page (#187).
    private func pageAlert(message: String, host: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = PopupPolicy.alertTitle(host: host, site: site)
        alert.informativeText = message
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Do not show more alerts from this page"
        return alert
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        blocksAlerts = false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        // A new page load stops the old one. That is not an error for the person.
        guard nsError.code != NSURLErrorCancelled else { return }
        errorMessage = "\(site.name) did not load: \(error.localizedDescription)"
    }
}

/// When a site asks for a file, which file the app gives it.
enum UploadChoice {
    /// The clip, when there is one, it exists, and the page that asks is on the site of the tab
    /// (#187). Nil means: show the normal open panel.
    static func file(for clip: URL?, allowsDirectories: Bool, originHost: String?, site: SocialSite,
                     exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL? {
        guard !allowsDirectories, site.owns(host: originHost), let clip, exists(clip) else { return nil }
        return clip
    }
}

/// New windows and alerts from the pages in the built-in browser (#187).
enum PopupPolicy {
    enum Decision: Equatable {
        /// A window of the app, for a login on a site or with Apple or Google.
        case inApp
        /// Another web site: the default browser opens it.
        case defaultBrowser
        /// Not a web address, for example a file or another app: nothing opens.
        case ignore
    }

    /// The login domains that can open a window in the app, next to the built-in sites.
    static let loginDomains = ["apple.com", "google.com"]

    static func decision(for url: URL?) -> Decision {
        // A page often opens an empty window, then sends it to the login. The title follows it.
        guard let url, !url.absoluteString.isEmpty, url.absoluteString != "about:blank" else { return .inApp }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return .ignore }
        let host = url.host()?.lowercased() ?? ""
        let onSite = SocialSite.builtInBrowserSites.contains { $0.owns(host: host) }
        let onLogin = loginDomains.contains { host == $0 || host.hasSuffix("." + $0) }
        return onSite || onLogin ? .inApp : .defaultBrowser
    }

    /// "appleid.apple.com – X": the real host first, then the tab.
    static func title(for url: URL?, site: SocialSite) -> String {
        guard let host = url?.host(), !host.isEmpty else { return site.name }
        return "\(host) – \(site.name)"
    }

    /// "x.com says": the host of the page that shows the alert.
    static func alertTitle(host: String, site: SocialSite) -> String {
        host.isEmpty ? site.name : "\(host) says"
    }
}

/// How the built-in browser names itself to the sites.
enum BrowserIdentity {
    /// "Version/18.5 Safari/605.1.15". It follows the WebKit part of the user agent, so the sites
    /// see the same browser as Safari on this Mac.
    static let applicationName = "Version/\(safariVersion()) Safari/605.1.15"

    /// The major and minor version of Safari on this Mac, else "18.0".
    static func safariVersion(bundle: Bundle? = Bundle(path: "/Applications/Safari.app")) -> String {
        guard let full = bundle?.infoDictionary?["CFBundleShortVersionString"] as? String else { return "18.0" }
        let parts = full.split(separator: ".").prefix(2)
        return parts.count == 2 ? parts.joined(separator: ".") : "\(parts.first ?? "18").0"
    }
}
