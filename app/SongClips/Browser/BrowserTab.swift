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
    /// dialog. Without a clip, the normal open panel shows.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        if let file = UploadChoice.file(for: fileForUpload, allowsDirectories: parameters.allowsDirectories) {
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

    /// A link or a login that opens a new window (for example "Continue with Apple") opens in a
    /// small window of its own, so the login can report back to the page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 680), configuration: configuration)
        popup.uiDelegate = self
        let window = NSWindow(contentRect: popup.frame, styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = site.name
        window.contentView = popup
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        popups.append(window)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let window = popups.first(where: { $0.contentView === webView }) else { return }
        window.close()
        popups.removeAll { $0 === window }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.messageText = site.name
        alert.informativeText = message
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = site.name
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    // MARK: WKNavigationDelegate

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
    /// The clip, when there is one and it exists. Nil means: show the normal open panel.
    static func file(for clip: URL?, allowsDirectories: Bool,
                     exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL? {
        guard !allowsDirectories, let clip, exists(clip) else { return nil }
        return clip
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
