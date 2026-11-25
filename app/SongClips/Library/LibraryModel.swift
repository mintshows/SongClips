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

    init(database: AppDatabase) {
        self.database = database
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
