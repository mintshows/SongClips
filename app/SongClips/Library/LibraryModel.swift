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
final class LibraryModel: UndoRegistering {
    private(set) var summaries: [ClipSummary] = []
    private(set) var errorMessage: String?
    var filter: LibraryFilter = .all
    var searchText = ""
    var selectedClipID: Int64?

    private let database: AppDatabase
    /// Runs the direct posts. The Share screen uses the same center.
    let posting: PostingCenter
    /// The folder that the library paths start from. Tests use a temporary folder.
    private let filesRoot: URL
    /// Moves a file to the Trash. Tests remove it.
    private let discard: (URL) -> Void

    @ObservationIgnored weak var undoManager: UndoManager?
    /// The folders of deleted clips that Undo can still put back, in the holding folder.
    @ObservationIgnored private var heldFolders: Set<URL> = []

    init(database: AppDatabase, posting: PostingCenter? = nil, filesRoot: URL = AppInfo.supportFolder,
         discard: @escaping (URL) -> Void = { try? FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.database = database
        self.posting = posting ?? PostingCenter(database: database, accounts: AppAccounts())
        self.filesRoot = filesRoot
        self.discard = discard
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

    // MARK: Delete and undo

    /// The folder for the files of deleted clips, while Undo can put them back (issue #67).
    static func holdingFolder(in root: URL) -> URL {
        root.appending(path: "deleted", directoryHint: .isDirectory)
    }

    /// Moves the files that an earlier run of the app held to the Trash. Undo cannot put them back.
    static func emptyHoldingFolder(in root: URL = AppInfo.supportFolder) {
        let folder = holdingFolder(in: root)
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for item in items { try? FileManager.default.trashItem(at: item, resultingItemURL: nil) }
    }

    /// Deletes the clip records. Its folder goes to the holding folder, so Undo can put it back.
    func delete(_ summary: ClipSummary) {
        guard let id = summary.clip.id else { return }
        let folder = filesRoot.appending(path: summary.clip.folderPath)
        let held = Self.holdingFolder(in: filesRoot).appending(path: summary.clip.uuid, directoryHint: .isDirectory)
        let hasFiles = FileManager.default.fileExists(atPath: folder.path)
        do {
            if hasFiles {
                try FileManager.default.createDirectory(at: held.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: held)
                try FileManager.default.moveItem(at: folder, to: held)
            }
            do {
                try database.deleteClip(id: id)
            } catch {
                if hasFiles { try? FileManager.default.moveItem(at: held, to: folder) }
                throw error
            }
        } catch {
            errorMessage = "The clip could not be deleted: \(error.localizedDescription)"
            return
        }
        if hasFiles { heldFolders.insert(held) }
        if selectedClipID == id { selectedClipID = nil }
        summaries.removeAll { $0.clip.id == id }
        guard let undoManager else {
            // No Undo: the files go to the Trash now.
            if hasFiles { trashHeld(held) }
            return
        }
        undoManager.registerUndo(withTarget: self) { model in
            model.restore(summary, from: hasFiles ? held : nil)
        }
        undoManager.setActionName("Delete Clip")
        notice = Notice(text: "“\(summary.song.title)” is deleted. Choose Edit › Undo Delete Clip (⌘Z) to get it back.",
                        systemImage: "trash")
    }

    /// Puts a deleted clip back: its records with the same IDs, and its files.
    func restore(_ summary: ClipSummary, from held: URL?) {
        let folder = filesRoot.appending(path: summary.clip.folderPath)
        do {
            if let held {
                try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: held, to: folder)
                heldFolders.remove(held)
            }
            _ = try database.insertClip(summary.clip, renders: summary.renders, posts: summary.posts)
        } catch {
            errorMessage = "The clip could not be put back: \(error.localizedDescription)"
            return
        }
        if !summaries.contains(where: { $0.clip.id == summary.clip.id }) {
            summaries.append(summary)
            summaries.sort { $0.clip.createdAt > $1.clip.createdAt }
        }
        selectedClipID = summary.clip.id
        if notice?.systemImage == "trash" { notice = nil }
        undoManager?.registerUndo(withTarget: self) { $0.delete(summary) }
        undoManager?.setActionName("Delete Clip")
    }

    /// Undo cannot put the deleted clips back any more, so their files go to the Trash.
    func removeUndoActions() {
        undoManager?.removeAllActions(withTarget: self)
        for held in heldFolders { trashHeld(held) }
    }

    private func trashHeld(_ held: URL) {
        heldFolders.remove(held)
        if FileManager.default.fileExists(atPath: held.path) { discard(held) }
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
