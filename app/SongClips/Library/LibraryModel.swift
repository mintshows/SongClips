import Foundation

/// The Library filters from the prototype.
enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case notPosted = "Not posted"
    case posted = "Posted"
    case needsAttention = "Needs attention"

    var id: String { rawValue }

    func includes(_ summary: ClipSummary) -> Bool {
        switch (self, summary.postState) {
        case (.all, _): true
        case (.notPosted, .notPosted): true
        case (.posted, .posted): true
        case (.needsAttention, .needsAttention): true
        default: false
        }
    }
}

extension ClipSummary {
    /// True when every word of the search text is in the song, artist, album or caption.
    func matches(search text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = [song.title, song.artist, song.album ?? "", source?.title ?? ""].joined(separator: " ")
        return words.allSatisfy { haystack.localizedStandardContains($0) }
    }

    /// "Not posted", "Posted on 2 sites" or "Needs attention".
    var postStateText: String {
        switch postState {
        case .notPosted: "Not posted"
        case .posted(let sites): sites == 1 ? "Posted on 1 site" : "Posted on \(sites) sites"
        case .needsAttention: "Needs attention"
        }
    }
}

/// State of the Library screen. It follows the database, so new clips appear at once.
@Observable @MainActor
final class LibraryModel {
    private(set) var summaries: [ClipSummary] = []
    private(set) var errorMessage: String?
    var filter: LibraryFilter = .all
    var searchText = ""
    var selectedClipID: Int64?

    private let database: AppDatabase
    /// Runs the direct posts. The Share screen uses the same center.
    let posting: PostingCenter

    init(database: AppDatabase, posting: PostingCenter? = nil) {
        self.database = database
        self.posting = posting ?? PostingCenter(database: database, accounts: AppAccounts())
    }

    var visible: [ClipSummary] {
        summaries.filter { filter.includes($0) && $0.matches(search: searchText) }
    }

    var selected: ClipSummary? {
        summaries.first { $0.clip.id == selectedClipID }
    }

    func count(for filter: LibraryFilter) -> Int {
        summaries.filter(filter.includes).count
    }

    /// Runs until the task is cancelled.
    func observe() async {
        do {
            for try await summaries in database.observeClipSummaries() {
                self.summaries = summaries
                if let id = selectedClipID, !summaries.contains(where: { $0.clip.id == id }) {
                    selectedClipID = nil
                }
            }
        } catch {
            errorMessage = "The library could not be read: \(error.localizedDescription)"
        }
    }

    /// Deletes the clip records and its folder under clips/.
    func delete(_ summary: ClipSummary) {
        guard let id = summary.clip.id else { return }
        do {
            try database.deleteClip(id: id)
            let folder = AppInfo.fileURL(forLibraryPath: summary.clip.folderPath)
            if FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
            }
        } catch {
            errorMessage = "The clip could not be deleted: \(error.localizedDescription)"
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: Old clips (issue #9)

    /// A short result message for the banner, for example after an import or a save to Photos.
    struct Notice: Equatable {
        var text: String
        var systemImage: String
    }

    private(set) var notice: Notice?
    private(set) var isImporting = false
    /// The clips that are being saved to Photos now.
    private(set) var savingToPhotos: Set<Int64> = []

    /// Imports the clips from iCloud Drive/SocialSongClips. The automatic import at first launch
    /// shows no message when it finds nothing.
    func importOldClips(automatic: Bool = false) async {
        guard !isImporting else { return }
        isImporting = true
        let report = await OldClipImporter(database: database).run()
        isImporting = false
        notice = Self.importMessage(for: report, automatic: automatic)
            .map { Notice(text: $0, systemImage: "icloud.and.arrow.down") }
    }

    func dismissNotice() { notice = nil }

    // MARK: Photos (issue #10)

    func saveToPhotos(_ summary: ClipSummary) async {
        guard let id = summary.clip.id, let video = summary.render(.video), !savingToPhotos.contains(id) else { return }
        savingToPhotos.insert(id)
        defer { savingToPhotos.remove(id) }
        do {
            let outcome = try await PhotosSaver.save(video: AppInfo.fileURL(forLibraryPath: video.path))
            notice = Notice(text: "“\(summary.song.title)”: \(outcome.message)", systemImage: "photo.on.rectangle.angled")
        } catch {
            errorMessage = "“\(summary.song.title)” was not added to Photos: \(error.localizedDescription)"
        }
    }

    // MARK: Post history (issue #17)

    /// The account of the app on the site, or nil when the app does not post there directly.
    func accountName(for site: SocialSite) -> String? { posting.accounts.accountName(for: site) }

    /// True when a new try must start on the Share screen: the clip post did not go out, and the
    /// library has no caption for it.
    func needsShareScreen(_ summary: ClipSummary, on site: SocialSite) -> Bool {
        !summary.isClipPosted(on: site) && summary.clip.shareDraft == nil
    }

    /// The sites with a failed or unfinished post that the app can try again from the Library.
    func retrySites(_ summary: ClipSummary) -> [SocialSite] {
        summary.sitesNeedingAttention.filter { accountName(for: $0) != nil && !needsShareScreen(summary, on: $0) }
    }

    /// Posts again the parts of the thread that are not on the site. When the clip post is on
    /// the site, only the reply goes out. The caption is the one saved on the Share screen.
    func retry(_ summary: ClipSummary, on site: SocialSite, defaults: UserDefaults = .standard) async {
        guard let id = summary.clip.id else { return }
        let share = ShareModel(clipId: id, database: database, defaults: defaults, posting: posting)
        if share.isTooLong(on: site) {
            errorMessage = "The text is too long for \(site.name). Change it on the Share screen, then post again."
            return
        }
        await share.post(on: site)
        if let error = share.errorMessage {
            errorMessage = error
        } else {
            notice = Notice(text: "“\(summary.song.title)” is posted to \(site.name).", systemImage: "paperplane")
        }
    }

    /// Tries again each site in `retrySites`, one after the other.
    func retryAll(_ summary: ClipSummary) async {
        for site in retrySites(summary) { await retry(summary, on: site) }
    }

    /// Deletes the clip post and its reply on the site, then removes the records.
    func deletePosts(_ summary: ClipSummary, on site: SocialSite) async {
        guard let id = summary.clip.id else { return }
        do {
            try await posting.delete(clipId: id, on: site)
            notice = Notice(text: "The \(site.name) post of “\(summary.song.title)” is deleted.", systemImage: "trash")
        } catch {
            errorMessage = "\(site.name): the post was not deleted. \(error.localizedDescription)"
        }
    }

    /// Removes the records of the clip on the site. The posts on the site do not change.
    func removeHistory(_ summary: ClipSummary, on site: SocialSite) {
        guard let id = summary.clip.id else { return }
        do {
            try database.deletePosts(clipId: id, site: site)
        } catch {
            errorMessage = "The post record was not removed: \(error.localizedDescription)"
        }
    }

    nonisolated static func importMessage(for report: OldClipImporter.Report, automatic: Bool) -> String? {
        let place = "iCloud Drive › SocialSongClips"
        var parts: [String] = []
        switch (report.imported, report.skipped) {
        case (0, 0):
            if automatic && report.failures.isEmpty { return nil }
            parts.append("No clips from the old scripts were found in \(place).")
        case (0, let skipped):
            if automatic && report.failures.isEmpty { return nil }
            parts.append(skipped == 1 ? "The clip in \(place) is already in the library."
                                      : "All \(skipped) clips in \(place) are already in the library.")
        case (let imported, _):
            parts.append(imported == 1
                ? "Found 1 clip from the old scripts in \(place). The app copied it and read its links and post history. The original file is unchanged."
                : "Found \(imported) clips from the old scripts in \(place). The app copied them and read their links and post history. The original files are unchanged.")
        }
        if !report.failures.isEmpty {
            parts.append("Not imported: " + report.failures.joined(separator: "; "))
        }
        return parts.joined(separator: " ")
    }
}
