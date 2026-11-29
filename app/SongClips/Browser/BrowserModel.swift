import AppKit
import Observation
import SwiftUI

/// The Post in Browser screen: one tab for each site, and the clip to post. Issue #16.
/// The app keeps one model, so the pages stay while you use the other screens.
@Observable @MainActor
final class BrowserModel {
    let database: AppDatabase
    var selectedSite: SocialSite = .x
    /// The clip to post. Its video goes to the site when the site asks for a file.
    var clipId: Int64? { didSet { updateUploadFile() } }
    var errorMessage: String?

    /// Not observed: `tab(for:)` adds a tab while the view draws. Each tab is observable itself.
    @ObservationIgnored private(set) var tabs: [SocialSite: BrowserTab] = [:]
    /// The clip summary, kept current by `LibraryModel` through `update(summaries:)`.
    private(set) var clip: ClipSummary?

    init(database: AppDatabase) {
        self.database = database
    }

    /// The tab of a site. It is made the first time it is needed.
    func tab(for site: SocialSite) -> BrowserTab {
        if let tab = tabs[site] { return tab }
        let tab = BrowserTab(site: site)
        tab.fileForUpload = videoURL
        tabs[site] = tab
        return tab
    }

    /// Follows the library, so the clip and its post status stay current.
    func update(summaries: [ClipSummary]) {
        clip = clipId.flatMap { id in summaries.first { $0.clip.id == id } }
        if clipId != nil, clip == nil { clipId = nil }
        updateUploadFile()
    }

    func choose(_ summary: ClipSummary) {
        clip = summary
        clipId = summary.clip.id
    }

    /// Chooses a clip by its id. Nil, or an id that is not in the library, means no clip.
    func choose(clipId id: Int64?, in summaries: [ClipSummary]) {
        if let summary = id.flatMap({ id in summaries.first { $0.clip.id == id } }) {
            choose(summary)
        } else {
            clip = nil
            clipId = nil
        }
    }

    /// The clips in the clip menu: the newest clips, and also the chosen clip when it is older.
    func menuClips(from summaries: [ClipSummary], limit: Int = 30) -> [ClipSummary] {
        var clips = Array(summaries.prefix(limit))
        if let clip, !clips.contains(where: { $0.clip.id == clip.clip.id }) { clips.append(clip) }
        return clips
    }

    /// The value of the clip menu when no clip is chosen. It says what to do.
    /// The 3 steps to post the chosen clip on a site (#168).
    enum PostStep: Int, CaseIterable, Identifiable {
        case pasteText = 1, addVideo, markPosted
        var id: Int { rawValue }
    }

    /// The clip whose text was copied last with Copy Text. Step 1 is done for this clip.
    private(set) var copiedClipId: Int64?
    /// For each site, the clip whose text the tab put into a new post (#180). Step 1 is done
    /// for this clip on this site.
    private(set) var filledClipIds: [SocialSite: Int64] = [:]

    /// True when the step is done for the chosen clip on the site.
    func isDone(_ step: PostStep, on site: SocialSite) -> Bool {
        guard let clipId else { return false }
        switch step {
        case .pasteText:
            return copiedClipId == clipId || postText.isEmpty || hasFilledText(on: site)
        case .addVideo:
            guard let videoURL else { return false }
            return tabs[site]?.gaveFile == videoURL || isPosted(on: site)
        case .markPosted:
            return isPosted(on: site)
        }
    }

    /// The first step that is not done. Nil when all steps are done or no clip is chosen.
    func currentStep(on site: SocialSite) -> PostStep? {
        guard clipId != nil else { return nil }
        return PostStep.allCases.first { !isDone($0, on: site) }
    }

    /// True when the step has nothing to do: a clip with no caption and no links has no text to paste.
    func isSkipped(_ step: PostStep) -> Bool {
        step == .pasteText && clipId != nil && postText.isEmpty
    }

    /// The line under the post steps (#181): what to do in the current step, or that the clip is posted.
    func stepHint(on site: SocialSite) -> String {
        guard clipId != nil else { return "" }
        switch currentStep(on: site) {
        case .pasteText:
            if site.fillsInText {
                return "Click New Post with Text. \(site.name) opens a new post with the caption and the links in it."
            }
            return "Click Copy Text. Then start a new post on \(site.name) and press ⌘V to paste the caption and the links."
        case .addVideo:
            let before = isSkipped(.pasteText) ? "This clip has no text. Write the post on \(site.name). "
                : hasFilledText(on: site) ? "The new post has the text. " : ""
            return before + "\(site.mediaButtonHint) The app gives \(site.name) this clip. You do not choose a file."
        case .markPosted:
            return "Click Post on \(site.name). Then click Mark as Posted, so the Library shows the post."
        case nil:
            return "Posted on \(site.name). The Library shows the post."
        }
    }

    static let noClipTitle = "Choose a Clip…"
    /// The line under the clip menu when no clip is chosen: the steps in this window.
    static let noClipHint = "Choose a clip, then open a site to post it."

    /// The name of a clip in the clip menu and in the window subtitle.
    static func menuTitle(of summary: ClipSummary) -> String {
        "\(summary.song.artist) – \(summary.song.title)"
    }

    /// The window subtitle: the chosen clip, or "No clip chosen".
    static func subtitle(for clip: ClipSummary?) -> String {
        clip.map(menuTitle(of:)) ?? "No clip chosen"
    }

    /// Opens a page of a site for a clip (from the Share screen). The page is the new post of
    /// the site, so on a site that takes the text, the post has the text.
    func open(_ site: SocialSite, url: URL, clipId: Int64, summaries: [ClipSummary]) {
        self.clipId = clipId
        update(summaries: summaries)
        selectedSite = site
        tab(for: site).load(url)
        if site.fillsInText, !postText.isEmpty { filledClipIds[site] = clipId }
    }

    // MARK: New post with the text (#180)

    /// True when the tab of the site put the text of the chosen clip into a new post.
    func hasFilledText(on site: SocialSite) -> Bool {
        clipId != nil && filledClipIds[site] == clipId
    }

    /// The new-post page of the site with the text of the chosen clip in it. Nil when the site
    /// does not take the text (Facebook, Instagram, TikTok) or the clip has no text.
    func composeURL(on site: SocialSite, defaults: UserDefaults = .standard) -> URL? {
        guard clipId != nil, site.fillsInText, !postText.isEmpty else { return nil }
        return site.composeURL(text: postText, mastodonServer: defaults.string(forKey: MastodonServer.key) ?? "")
    }

    /// Opens a new post on the site with the text of the chosen clip in it. Step 1 is then done.
    func startPost(on site: SocialSite) {
        guard let url = composeURL(on: site), let clipId else { return }
        tab(for: site).load(url)
        filledClipIds[site] = clipId
    }

    /// The first page of an empty tab: a new post with the text when the site takes it, or else
    /// the home page of the site.
    func loadFirstPage(on site: SocialSite) {
        let tab = tab(for: site)
        guard !tab.hasPage else { return }
        if composeURL(on: site) != nil { startPost(on: site) } else { tab.loadHomeIfEmpty() }
    }

    // MARK: Clip

    var videoURL: URL? { clip.flatMap(ClipSharing.videoURL(of:)) }

    private func updateUploadFile() {
        for tab in tabs.values { tab.fileForUpload = videoURL }
    }

    /// The text of the post: the caption from the Share screen and the streaming links.
    var postText: String {
        guard let clip else { return "" }
        return ShareDraft(json: clip.clip.shareDraft).text(linksPost: clip.clip.caption)
    }

    func copyText(to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(postText, forType: .string)
        copiedClipId = clipId
    }

    // MARK: Post status

    func post(on site: SocialSite) -> Post? { clip?.post(on: site) }

    func isPosted(on site: SocialSite) -> Bool {
        guard let status = post(on: site)?.status else { return false }
        return status == .posted || status == .marked
    }

    /// The address of the post to keep with Mark as Posted: the page of the tab, when that page
    /// is one post.
    func suggestedPostURL(for site: SocialSite) -> String {
        guard let url = tabs[site]?.url, site.isPostURL(url) else { return "" }
        return url.absoluteString
    }

    func markPosted(on site: SocialSite, url: String) {
        guard let clipId else { return }
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try database.markPosted(clipId: clipId, site: site, url: trimmed.isEmpty ? nil : trimmed)
        } catch {
            errorMessage = "The post was not recorded: \(error.localizedDescription)"
        }
    }

    func unmarkPosted(on site: SocialSite) {
        guard let clipId else { return }
        do {
            try database.unmarkPosted(clipId: clipId, site: site)
        } catch {
            errorMessage = "The post record was not removed: \(error.localizedDescription)"
        }
    }
}

/// Opens a site in the Post in Browser screen, for a clip. ContentView supplies it.
struct OpenBrowserTabAction {
    let run: @MainActor (_ site: SocialSite, _ url: URL, _ clipId: Int64) -> Void

    @MainActor func callAsFunction(_ site: SocialSite, url: URL, clipId: Int64) { run(site, url, clipId) }
}

extension EnvironmentValues {
    @Entry var openBrowserTab: OpenBrowserTabAction? = nil
}
