import AppKit
import Foundation
import Observation

/// The state of the Share screen for one clip.
@Observable @MainActor
final class ShareModel {
    let clipId: Int64
    let database: AppDatabase
    private let defaults: UserDefaults

    private(set) var summary: ClipSummary?
    var draft: ShareDraft
    /// The draft as it is in the library. Nil when the library has no draft yet.
    private var savedDraft: ShareDraft?
    /// The sites opened in the browser while this screen is open.
    private(set) var opened: Set<SocialSite> = []
    var message: String?
    var errorMessage: String?

    init(clipId: Int64, database: AppDatabase, defaults: UserDefaults = .standard) {
        self.clipId = clipId
        self.database = database
        self.defaults = defaults
        let summary = try? database.clipSummary(id: clipId)
        self.summary = summary
        draft = ShareDraft(json: summary?.clip.shareDraft, defaults: defaults)
        savedDraft = summary?.clip.shareDraft == nil ? nil : draft
    }

    /// Follows the library, so the post status changes when a record changes.
    func observe() async {
        do {
            for try await summary in database.observeClipSummary(id: clipId) { self.summary = summary }
        } catch {
            errorMessage = "The library could not be read: \(error.localizedDescription)"
        }
    }

    // MARK: Text

    /// The links post of the clip: the reply text with the streaming links.
    var linksPost: String? {
        summary?.clip.caption.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    /// The text that goes into each post.
    var postText: String { draft.text(linksPost: linksPost) }

    func count(on site: SocialSite) -> Int { site.count(postText) }
    func isTooLong(on site: SocialSite) -> Bool { count(on: site) > site.limit }

    var hashtags: [String] { Hashtags.suggestions(artist: summary?.song.artist ?? "") }

    func toggleHashtag(_ tag: String) { draft.caption = Hashtags.toggle(tag, in: draft.caption) }

    // MARK: Sites

    func isSelected(_ site: SocialSite) -> Bool { draft.sites.contains(site) }

    func setSelected(_ site: SocialSite, _ on: Bool) {
        var sites = Set(draft.sites)
        if on { sites.insert(site) } else { sites.remove(site) }
        draft.sites = SocialSite.allCases.filter(sites.contains)
        ShareDefaults.set(draft.sites, in: defaults)
    }

    /// Saves the draft when it changed. A new draft that nobody changed is not saved.
    func saveDraft() {
        guard draft != (savedDraft ?? ShareDraft(json: nil, defaults: defaults)) else { return }
        do {
            try database.saveShareDraft(clipId: clipId, draft: draft)
            savedDraft = draft
        } catch {
            errorMessage = "The caption was not saved: \(error.localizedDescription)"
        }
    }

    // MARK: Browser

    var videoURL: URL? { summary.flatMap(ClipSharing.videoURL(of:)) }

    /// Copies the text, then opens the page that starts a new post. X, Threads, Instagram and
    /// Facebook open in the Post in Browser screen when `inApp` is given, the other sites in the
    /// default browser.
    func open(_ site: SocialSite, inApp: OpenBrowserTabAction? = nil, pasteboard: NSPasteboard = .general) {
        copyText(to: pasteboard)
        let server = defaults.string(forKey: MastodonServer.key) ?? ""
        guard let url = site.composeURL(text: postText, mastodonServer: server) else { return }
        opened.insert(site)
        if site.usesBuiltInBrowser, let inApp {
            inApp(site, url: url, clipId: clipId)
            message = site.fillsInText
                ? "\(site.name) opened in Post in Browser with the text filled in."
                : "\(site.name) opened in Post in Browser. The text is copied: paste it."
            return
        }
        NSWorkspace.shared.open(url)
        message = site.fillsInText
            ? "\(site.name) opened with the text filled in. Drag the video into the post."
            : "\(site.name) opened. The text is copied: paste it, then drag the video into the post."
    }

    /// The checked sites without a post. A failed or unfinished post counts as no post.
    var sitesToOpen: [SocialSite] {
        draft.sites.filter { site in
            guard let post = post(on: site) else { return true }
            return post.status == .failed || post.status == .pending
        }
    }

    /// Opens each checked site that has no post yet. When a site opens in the default browser,
    /// Finder shows the video, so you can drag it into the post.
    func openSelected(inApp: OpenBrowserTabAction? = nil, pasteboard: NSPasteboard = .general) {
        let sites = sitesToOpen
        guard !sites.isEmpty else { return }
        let inAppSites = inApp == nil ? [] : sites.filter(\.usesBuiltInBrowser)
        let outside = sites.filter { !inAppSites.contains($0) }
        for site in outside { open(site, pasteboard: pasteboard) }
        if !outside.isEmpty, let videoURL { ClipSharing.showInFinder(videoURL) }
        // The last site that opens is the tab that shows, so the first site opens last.
        for site in inAppSites.reversed() { open(site, inApp: inApp, pasteboard: pasteboard) }
        if sites.count > 1 {
            message = "\(sites.count) sites opened. The text is copied. Add the video to each post, then mark each one as posted."
        }
    }

    func copyText(to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(postText, forType: .string)
    }

    // MARK: Post status

    func post(on site: SocialSite) -> Post? { summary?.post(on: site) }

    func markPosted(_ site: SocialSite, url: String? = nil) {
        do {
            try database.markPosted(clipId: clipId, site: site, url: url)
            opened.remove(site)
        } catch {
            errorMessage = "The post was not recorded: \(error.localizedDescription)"
        }
    }

    func unmarkPosted(_ site: SocialSite) {
        do {
            try database.unmarkPosted(clipId: clipId, site: site)
        } catch {
            errorMessage = "The post record was not removed: \(error.localizedDescription)"
        }
    }

    /// The summary line in the footer.
    var plan: String {
        guard !draft.sites.isEmpty else { return "Check the sites to post to." }
        let sites = sitesToOpen
        guard !sites.isEmpty else { return "The clip is posted on all checked sites." }
        let tooLong = sites.filter(isTooLong(on:))
        if !tooLong.isEmpty {
            return "The text is too long for " + ListFormatter.localizedString(byJoining: tooLong.map(\.name)) + "."
        }
        let opens = "Opens " + ListFormatter.localizedString(byJoining: sites.map(\.name)) + "."
        let direct = sites.contains(.bluesky) || sites.contains(.mastodon)
        return direct ? opens + " Direct posting to Bluesky and Mastodon comes in a later update." : opens
    }
}
