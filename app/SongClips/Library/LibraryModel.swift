import Foundation

/// The groups of the Library. The sidebar lists them (issue #71): the post states, then the formats.
enum LibraryFilter: Hashable, Identifiable {
    case all
    case notPosted
    case posted
    case needsAttention
    /// The clips made in one video format, for example 9:16.
    case format(ClipFormat)

    /// The post-state groups, in sidebar order.
    static let postStates: [LibraryFilter] = [.all, .notPosted, .posted, .needsAttention]
    /// A group for each video format, in sidebar order.
    static let formats: [LibraryFilter] = ClipFormat.allCases.map(LibraryFilter.format)

    var id: Self { self }

    /// The name in the sidebar and in the window title.
    var title: String {
        switch self {
        case .all: "All Clips"
        case .notPosted: "Not Posted"
        case .posted: "Posted"
        case .needsAttention: "Needs Attention"
        case .format(let format): format.label
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .notPosted: "tray"
        case .posted: "paperplane"
        case .needsAttention: "exclamationmark.triangle"
        case .format(.vertical): "rectangle.ratio.9.to.16"
        case .format(.portrait): "rectangle.ratio.3.to.4"
        case .format(.square): "square"
        case .format(.landscape): "rectangle.ratio.16.to.9"
        }
    }

    /// The window subtitle of a group: "10 clips", "1 clip" or "No clips".
    static func countText(_ count: Int) -> String {
        switch count {
        case 0: "No clips"
        case 1: "1 clip"
        default: "\(count) clips"
        }
    }

    func includes(_ summary: ClipSummary) -> Bool {
        switch (self, summary.postState) {
        case (.all, _): true
        case (.notPosted, .notPosted): true
        case (.posted, .posted): true
        case (.needsAttention, .needsAttention): true
        case (.format(let format), _): summary.style.format == format
        default: false
        }
    }

    /// True when a clip that renders now belongs in this group. A new clip is not posted yet.
    func includes(_ job: RenderJob) -> Bool {
        switch self {
        case .all, .notPosted: true
        case .posted, .needsAttention: false
        case .format(let format): job.style.format == format
        }
    }
}

extension Clip {
    /// The part of the song, for example "4:30–5:00". The grid shows it to tell apart the clips
    /// of one song. VoiceOver reads it with " to " as the separator.
    func rangeText(separator: String = "–") -> String {
        formatTime(startSeconds) + separator + formatTime(startSeconds + lengthSeconds)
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
    /// The selected clips (issue #68). Click, ⌘-click, ⇧-click and the arrow keys change it.
    var selection: Set<Int64> = [] {
        didSet { showsInspector = LibraryInspector.userShows(showsInspector, from: oldValue, to: selection) }
    }
    /// The choice of the toolbar button for the inspector. The inspector shows only while a clip
    /// is selected (`LibraryInspector`).
    var showsInspector = false
    /// The clip where a ⇧-click or ⇧-arrow selection starts.
    var anchorID: Int64?
    /// The clip that the arrow keys move from: the last clip that was clicked or reached.
    var cursorID: Int64?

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

    /// The one selected clip. Nil when no clip or more than one clip is selected.
    var selectedClipID: Int64? {
        get { selection.count == 1 ? selection.first : nil }
        set {
            selection = newValue.map { [$0] } ?? []
            anchorID = newValue
            cursorID = newValue
        }
    }

    /// Selects the clip and opens the inspector, for a clip that is done rendering or a clip
    /// that the app shows in the Library.
    func reveal(_ id: Int64) {
        selectedClipID = id
        showsInspector = true
    }

    var selected: ClipSummary? {
        guard let id = selectedClipID else { return nil }
        return summaries.first { $0.clip.id == id }
    }

    /// The selected clips, in the order of the library.
    var selectedSummaries: [ClipSummary] {
        summaries.filter { $0.clip.id.map(selection.contains) ?? false }
    }

    func count(for filter: LibraryFilter) -> Int {
        summaries.filter(filter.includes).count
    }

    /// Runs until the task is cancelled.
    func observe() async {
        do {
            for try await summaries in database.observeClipSummaries() {
                self.summaries = summaries
                let ids = Set(summaries.compactMap(\.clip.id))
                if !selection.isSubset(of: ids) { selection.formIntersection(ids) }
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

    /// A deleted clip that Undo can put back: its records, and its folder in the holding folder.
    struct DeletedClip {
        var summary: ClipSummary
        /// Nil when the clip had no folder.
        var held: URL?
    }

    /// "Delete Clip" or "Delete 3 Clips", for the menus and Edit › Undo.
    static func deleteName(count: Int) -> String {
        count == 1 ? "Delete Clip" : "Delete \(count) Clips"
    }

    func delete(_ summary: ClipSummary) { delete([summary]) }

    /// Deletes the clip records. The folders go to the holding folder, so one Undo puts all the
    /// clips back.
    func delete(_ list: [ClipSummary]) {
        let deleted = list.compactMap(deleteOne)
        guard !deleted.isEmpty else { return }
        guard let undoManager else {
            // No Undo: the files go to the Trash now.
            for clip in deleted { clip.held.map(trashHeld) }
            return
        }
        let name = Self.deleteName(count: deleted.count)
        undoManager.registerUndo(withTarget: self) { $0.restore(deleted) }
        undoManager.setActionName(name)
        let what = deleted.count == 1 ? "“\(deleted[0].summary.song.title)” is deleted" : "\(deleted.count) clips are deleted"
        notice = Notice(text: "\(what). Choose Edit › Undo \(name) (⌘Z) to get \(deleted.count == 1 ? "it" : "them") back.",
                        systemImage: "trash")
    }

    private func deleteOne(_ summary: ClipSummary) -> DeletedClip? {
        guard let id = summary.clip.id else { return nil }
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
            errorMessage = "“\(summary.song.title)” could not be deleted: \(error.localizedDescription)"
            return nil
        }
        if hasFiles { heldFolders.insert(held) }
        selection.remove(id)
        summaries.removeAll { $0.clip.id == id }
        return DeletedClip(summary: summary, held: hasFiles ? held : nil)
    }

    /// Puts deleted clips back: their records with the same IDs, and their files. They are selected.
    func restore(_ deleted: [DeletedClip]) {
        var restored: [ClipSummary] = []
        for clip in deleted {
            let summary = clip.summary
            let folder = filesRoot.appending(path: summary.clip.folderPath)
            do {
                if let held = clip.held {
                    try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: held, to: folder)
                    heldFolders.remove(held)
                }
                _ = try database.insertClip(summary.clip, renders: summary.renders, posts: summary.posts)
            } catch {
                errorMessage = "“\(summary.song.title)” could not be put back: \(error.localizedDescription)"
                continue
            }
            restored.append(summary)
            if !summaries.contains(where: { $0.clip.id == summary.clip.id }) { summaries.append(summary) }
        }
        guard !restored.isEmpty else { return }
        summaries.sort { $0.clip.createdAt > $1.clip.createdAt }
        selection = Set(restored.compactMap(\.clip.id))
        if notice?.systemImage == "trash" { notice = nil }
        undoManager?.registerUndo(withTarget: self) { $0.delete(restored) }
        undoManager?.setActionName(Self.deleteName(count: restored.count))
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
    /// The old clips in iCloud Drive › SocialSongClips that are not in the library yet, or nil
    /// before the first count.
    private(set) var newOldClipCount: Int?
    /// The clips that are being saved to Photos now.
    private(set) var savingToPhotos: Set<Int64> = []

    #if os(macOS)
    // The old clips of the Python scripts are in iCloud Drive on the Mac only.
    /// Imports the clips from iCloud Drive/SocialSongClips. The automatic import at first launch
    /// shows no message when it finds nothing.
    func importOldClips(automatic: Bool = false) async {
        guard !isImporting else { return }
        isImporting = true
        let report = await OldClipImporter(database: database).run()
        isImporting = false
        notice = Self.importMessage(for: report, automatic: automatic)
            .map { Notice(text: $0, systemImage: "icloud.and.arrow.down") }
        await countOldClips()
    }

    /// Counts the old clips that an import would add. It reads the folder off the main actor.
    func countOldClips(in folder: URL = OldClipImporter.defaultFolder) async {
        let importer = OldClipImporter(database: database, folder: folder)
        newOldClipCount = await Task.detached { importer.newVideoFiles().count }.value
    }
    #endif

    /// True when Import Old Clips can do something: no import runs now, and the folder has clips
    /// that are not in the library yet. Before the first count, the button works: the import
    /// then reports what it found.
    nonisolated static func canImportOldClips(isImporting: Bool, newClipCount: Int?) -> Bool {
        !isImporting && newClipCount != 0
    }

    /// The help of the Import Old Clips button. It tells why the button is off.
    nonisolated static func importOldClipsHelp(isImporting: Bool, newClipCount: Int?) -> String {
        let place = "iCloud Drive › SocialSongClips"
        if isImporting { return "The clips from the old scripts are being imported" }
        return switch newClipCount {
        case 0: "There are no new clips from the old scripts in \(place)"
        case 1: "Import the clip that the old scripts saved in \(place)"
        case let count?: "Import the \(count) clips that the old scripts saved in \(place)"
        case nil: "Import the clips that the old scripts saved in \(place)"
        }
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

    #if os(macOS)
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
    #endif
}
