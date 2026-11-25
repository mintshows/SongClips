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
}
