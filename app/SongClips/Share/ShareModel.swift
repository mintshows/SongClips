import Foundation
import Observation
import SwiftUI

/// The state of the Share screen for one clip.
@Observable @MainActor
final class ShareModel {
    let clipId: Int64
    let database: AppDatabase
    private let defaults: UserDefaults
    /// Runs the direct posts. The Library uses the same center.
    let posting: PostingCenter
    private var accounts: any PostingAccounts { posting.accounts }

    private(set) var summary: ClipSummary?
    var draft: ShareDraft
    /// The draft as it was when the screen opened, or as it was saved last. A draft that nobody
    /// changed is not saved.
    private var savedDraft: ShareDraft
    /// The sites opened in the browser while this screen is open.
    private(set) var opened: Set<SocialSite> = []
    var message: String?
    var errorMessage: String?
    /// The account of each site that posts directly, for example "@name.bsky.social".
    private(set) var accountNames: [SocialSite: String] = [:]
    /// What each site does now while a post goes out, for example "Uploading the video…".
    var working: [SocialSite: String] { posting.steps(clipId: clipId) }

    /// Give `posting` to share the posts that go on now with the other screens. Without it, the
    /// model makes its own center with `accounts`.
    init(clipId: Int64, database: AppDatabase, defaults: UserDefaults = .standard,
         accounts: (any PostingAccounts)? = nil, posting: PostingCenter? = nil) {
        self.clipId = clipId
        self.database = database
        self.defaults = defaults
        self.posting = posting ?? PostingCenter(database: database, accounts: accounts ?? AppAccounts(defaults: defaults))
        let summary = try? database.clipSummary(id: clipId)
        self.summary = summary
        let opened = ShareDraft(json: summary?.clip.shareDraft, defaults: defaults)
        draft = opened
        savedDraft = opened
        refreshAccounts()
        // A site with the clip on it already is not checked, so the main button and its line
        // name only the sites still to post to. The sites checked last for new clips stay as they are.
        draft.sites = draft.sites.filter(needsPost(on:))
        savedDraft = draft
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
        guard draft != savedDraft else { return }
        do {
            try database.saveShareDraft(clipId: clipId, draft: draft)
            savedDraft = draft
        } catch {
            errorMessage = "The caption was not saved: \(error.localizedDescription)"
        }
    }

    // MARK: Browser

    var videoURL: URL? { summary?.render(.video).map { AppInfo.fileURL(forLibraryPath: $0.path) } }

    #if os(macOS)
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
    #endif

    /// What the main button does with the checked sites.
    var scope: PostScope {
        PostScope(checked: draft.sites, needsPost: needsPost(on:), postsDirectly: postsDirectly,
                  isTooLong: isTooLong(on:), hasReply: { self.replyText(on: $0) != nil })
    }

    /// The checked sites without a post. A failed or unfinished post counts as no post.
    var sitesToPost: [SocialSite] { scope.sites }

    /// The checked sites without a post that get the clip directly.
    var directSites: [SocialSite] { scope.direct }

    /// The checked sites without a post that open in a browser.
    var browserSites: [SocialSite] { scope.browser }

    /// The one action of the site row now. Nil when the row needs no action.
    func nextStep(on site: SocialSite) -> SiteNextStep? {
        guard working[site] == nil else { return nil }
        if needsPost(on: site) {
            if site.supportsDirectPosting && !postsDirectly(site) && isSelected(site) { return .logIn }
            if opened.contains(site) && !postsDirectly(site) { return .markPosted }
            return nil
        }
        return post(on: site)?.webURL.map(SiteNextStep.viewPost)
    }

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

    #if os(iOS)
    /// Copies the text and returns the page that starts a new post on the site. The screen opens
    /// it: a site with an app on the iPhone opens in its app.
    func open(_ site: SocialSite, pasteboard: UIPasteboard = .general) -> URL? {
        copyText(to: pasteboard)
        let server = defaults.string(forKey: MastodonServer.key) ?? ""
        guard let url = site.composeURL(text: postText, mastodonServer: server) else { return nil }
        opened.insert(site)
        message = "\(site.name) opened. The text is copied: paste it if it is not filled in."
        return url
    }

    /// Copies the text before the share sheet shows the video. Each site then shows Mark as
    /// Posted, because the app cannot know where the video went.
    func shareToApps(_ sites: [SocialSite], pasteboard: UIPasteboard = .general) {
        copyText(to: pasteboard)
        opened.formUnion(sites)
        message = "The text is copied. Choose the app in the share sheet, paste the text, then mark each site as posted."
    }
    #endif

    #if os(macOS)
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
    #endif

    // MARK: Direct posting

    var isPosting: Bool { !working.isEmpty }

    #if os(macOS)
    /// The main button: opens each checked browser site, then posts to each checked direct site.
    /// A checked site with a post already is left out.
    func postToCheckedSites(inApp: OpenBrowserTabAction? = nil, pasteboard: NSPasteboard = .general) async {
        openSelected(inApp: inApp, pasteboard: pasteboard)
        await postSelected()
    }
    #endif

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
        do {
            try await posting.post(thread, clipId: clipId, on: site)
            message = "Posted to \(site.name)."
        } catch {
            errorMessage = "\(site.name): \(error.localizedDescription)"
        }
        refreshSummary()
    }

    /// Deletes the clip thread on the site, then removes its records from the library.
    func deletePosts(on site: SocialSite) async {
        guard working[site] == nil else { return }
        do {
            try await posting.delete(clipId: clipId, on: site)
            message = "The \(site.name) post is deleted."
        } catch {
            errorMessage = "\(site.name): the post was not deleted. \(error.localizedDescription)"
        }
        refreshSummary()
    }

    /// True when the post on the site went out through the app, so the app can delete it.
    func canDelete(on site: SocialSite) -> Bool {
        postsDirectly(site) && summary?.hasDirectPost(on: site) == true
    }

    /// Reads the clip again. `observe()` does this too, but it does not run in the tests.
    private func refreshSummary() {
        if let fresh = try? database.clipSummary(id: clipId) { summary = fresh }
    }

    #if os(macOS)
    func copyText(to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(postText, forType: .string)
    }
    #else
    func copyText(to pasteboard: UIPasteboard = .general) {
        pasteboard.string = postText
    }
    #endif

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
    var plan: String { scope.summary }
}
