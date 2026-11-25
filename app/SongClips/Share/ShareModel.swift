import AppKit
import Foundation
import Observation

/// The state of the Share screen for one clip.
@Observable @MainActor
final class ShareModel {
    let clipId: Int64
    let database: AppDatabase
    private let defaults: UserDefaults
    private let accounts: any PostingAccounts

    private(set) var summary: ClipSummary?
    var draft: ShareDraft
    /// The draft as it is in the library. Nil when the library has no draft yet.
    private var savedDraft: ShareDraft?
    /// The sites opened in the browser while this screen is open.
    private(set) var opened: Set<SocialSite> = []
    var message: String?
    var errorMessage: String?
    /// The account of each site that posts directly, for example "@name.bsky.social".
    private(set) var accountNames: [SocialSite: String] = [:]
    /// What each site does now while a post goes out, for example "Uploading the video…".
    private(set) var working: [SocialSite: String] = [:]

    init(clipId: Int64, database: AppDatabase, defaults: UserDefaults = .standard,
         accounts: (any PostingAccounts)? = nil) {
        self.clipId = clipId
        self.database = database
        self.defaults = defaults
        self.accounts = accounts ?? AppAccounts(defaults: defaults)
        let summary = try? database.clipSummary(id: clipId)
        self.summary = summary
        draft = ShareDraft(json: summary?.clip.shareDraft, defaults: defaults)
        savedDraft = summary?.clip.shareDraft == nil ? nil : draft
        refreshAccounts()
    }

    /// Reads the logins again, for example after a login in Settings.
    func refreshAccounts() {
        accountNames = Dictionary(uniqueKeysWithValues: SocialSite.allCases.compactMap { site in
            accounts.accountName(for: site).map { (site, $0) }
        })
    }

    /// True when the site gets the clip directly from the app, as a thread of two posts.
    func postsDirectly(_ site: SocialSite) -> Bool { accountNames[site] != nil }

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

    /// The text that goes into a post in the browser: the caption and the links post.
    var postText: String { draft.text(linksPost: linksPost) }

    /// The length of the text of the first post. A direct post has only the caption, because
    /// the links go in the reply.
    func count(on site: SocialSite) -> Int {
        postsDirectly(site) ? site.count(draft.caption.trimmingCharacters(in: .whitespacesAndNewlines)) : site.count(postText)
    }

    /// The text of the reply with the links, for a site that posts directly. Bluesky shows each
    /// link as a short label, so its reply is shorter than the links post.
    func replyText(on site: SocialSite) -> String? {
        guard postsDirectly(site), draft.addLinks, let linksPost else { return nil }
        return site == .bluesky ? BlueskyText.linksReply(linksPost).text : linksPost
    }

    func replyCount(on site: SocialSite) -> Int? { replyText(on: site).map(site.count) }

    func isTooLong(on site: SocialSite) -> Bool {
        count(on: site) > site.limit || (replyCount(on: site) ?? 0) > site.limit
    }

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
    var sitesToPost: [SocialSite] { draft.sites.filter(needsPost(on:)) }

    /// The checked sites without a post that get the clip directly.
    var directSites: [SocialSite] { sitesToPost.filter(postsDirectly) }

    /// The checked sites without a post that open in a browser.
    var browserSites: [SocialSite] { sitesToPost.filter { !postsDirectly($0) } }

    /// True when the site has no post of the clip yet. For a direct post, a missing reply also
    /// counts, so the reply can go out later.
    func needsPost(on site: SocialSite) -> Bool {
        let parts = summary?.posts(on: site) ?? []
        guard let first = parts.first(where: { $0.part == 1 }) else { return true }
        switch first.status {
        case .failed, .pending: return true
        case .marked: return false
        case .posted:
            guard replyText(on: site) != nil else { return false }
            return parts.first { $0.part == 2 }?.status != .posted
        }
    }

    /// Opens each checked site that has no post yet and does not get the clip directly. When a
    /// site opens in the default browser, Finder shows the video, so you can drag it into the post.
    func openSelected(inApp: OpenBrowserTabAction? = nil, pasteboard: NSPasteboard = .general) {
        let sites = browserSites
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

    // MARK: Direct posting

    var isPosting: Bool { !working.isEmpty }

    /// Posts the clip to each checked site that gets it directly and has no post yet.
    /// The sites post at the same time. A site with a text that is too long is left out.
    func postSelected() async {
        let sites = directSites.filter { !isTooLong(on: $0) && working[$0] == nil }
        guard !sites.isEmpty else { return }
        let tasks = sites.map { site in Task { await post(on: site) } }
        for task in tasks { await task.value }
    }

    /// Posts the clip thread to one site: the caption with the video, then the reply with the
    /// links. When the first post is in the library already, only the reply goes out.
    func post(on site: SocialSite) async {
        guard working[site] == nil else { return }
        guard let summary, let thread = ClipThread.make(summary: summary, draft: draft) else {
            errorMessage = "The clip has no video to post."
            return
        }
        saveDraft()
        working[site] = "Starting…"
        defer { working[site] = nil }
        do {
            let poster = try accounts.poster(for: site)
            try await ThreadPosting(database: database).post(
                thread, clipId: clipId, existing: summary.posts(on: site), with: poster
            ) { [weak self] text in self?.working[site] = text }
            message = "Posted to \(site.name)."
            refreshSummary()
        } catch {
            errorMessage = "\(site.name): \(error.localizedDescription)"
            refreshSummary()
        }
    }

    /// Deletes the clip thread on the site, then removes its records from the library.
    func deletePosts(on site: SocialSite) async {
        guard working[site] == nil, let summary else { return }
        working[site] = "Deleting…"
        defer { working[site] = nil }
        do {
            let poster = try accounts.poster(for: site)
            try await ThreadPosting(database: database).delete(clipId: clipId, existing: summary.posts(on: site), with: poster)
            message = "The \(site.name) post is deleted."
        } catch {
            errorMessage = "\(site.name): the post was not deleted. \(error.localizedDescription)"
        }
        refreshSummary()
    }

    /// True when the post on the site went out through the app, so the app can delete it.
    func canDelete(on site: SocialSite) -> Bool {
        postsDirectly(site) && (summary?.posts(on: site) ?? []).contains { $0.status == .posted && RemotePost($0) != nil }
    }

    /// Reads the clip again. `observe()` does this too, but it does not run in the tests.
    private func refreshSummary() {
        if let fresh = try? database.clipSummary(id: clipId) { summary = fresh }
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
        let sites = sitesToPost
        guard !sites.isEmpty else { return "The clip is posted on all checked sites." }
        let tooLong = sites.filter(isTooLong(on:))
        if !tooLong.isEmpty {
            return "The text is too long for " + names(tooLong) + "."
        }
        var parts: [String] = []
        let direct = directSites
        if !direct.isEmpty {
            let withReply = direct.contains { replyText(on: $0) != nil }
            parts.append("Posts to \(names(direct))" + (withReply ? ": the clip, then a reply with the links." : "."))
        }
        if !browserSites.isEmpty { parts.append("Opens \(names(browserSites)).") }
        return parts.joined(separator: " ")
    }

    private func names(_ sites: [SocialSite]) -> String {
        ListFormatter.localizedString(byJoining: sites.map(\.name))
    }
}
