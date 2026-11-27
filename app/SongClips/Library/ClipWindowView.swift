import QuickLook
import SwiftUI

/// One clip in its own window (issue #72), so you can put two clips side by side. A double-click
/// in the Library opens it. The window follows the library: a change in one window shows in all.
struct ClipWindowView: View {
    let clipId: Int64

    @State private var model: LibraryModel
    @State private var sheet: LibrarySheet?
    @State private var previewURL: URL?
    @Environment(\.renderQueue) private var queue
    @Environment(\.appDatabase) private var database

    init(clipId: Int64, database: AppDatabase, posting: PostingCenter) {
        self.clipId = clipId
        _model = State(initialValue: LibraryModel(database: database, posting: posting))
    }

    private var summary: ClipSummary? {
        model.summaries.first { $0.clip.id == clipId }
    }

    var body: some View {
        content
            .frame(minWidth: 520, minHeight: 560)
            .task { await model.observe() }
            .sheet(item: $sheet) { LibrarySheetView(sheet: $0, posting: model.posting) { sheet = nil } }
            .focusedSceneValue(\.libraryActions, actions)
            .quickLookPreview($previewURL)
            .registersUndo(in: [model])
    }

    @ViewBuilder
    private var content: some View {
        if let summary {
            VStack(spacing: 0) {
                if let message = model.errorMessage {
                    ErrorBanner(message: message) { model.dismissError() }
                }
                ClipDetailView(summary: summary, library: model,
                               isSavingToPhotos: model.savingToPhotos.contains(clipId),
                               onSaveToPhotos: { Task { await model.saveToPhotos(summary) } },
                               onPostToSites: { sheet = .share(clipId) },
                               onMakeAgain: { format in
                                   sheet = LibrarySheet.makeAgain(summary, in: format, queue: queue, database: database)
                               },
                               onDelete: { model.delete(summary) },
                               previewMaxHeight: 560,
                               // At the default size (760 × 820), the posts and the recipe show under the video.
                               previewHeightFraction: 0.55,
                               placement: .window)
            }
            .navigationTitle(summary.song.title)
            .navigationSubtitle(summary.song.artist)
            .toolbar {
                ToolbarItem {
                    if !ClipSharing.videoURLs(of: [summary]).isEmpty {
                        ClipsShareLink(summaries: [summary]) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .help("Share the clip")
                    }
                }
            }
        } else if model.summaries.isEmpty {
            ProgressView()
                .navigationTitle("Clip")
        } else {
            // The clip was deleted, in this window or in another one. Undo can bring it back.
            ContentUnavailableView("This clip is deleted", systemImage: "trash",
                                   description: Text("Choose Edit › Undo to get it back, or close the window."))
                .navigationTitle("Deleted Clip")
        }
    }

    /// The Library menu acts on the clip of this window.
    private var actions: LibraryActions? {
        guard let summary else { return nil }
        return LibraryActions(
            summaries: [summary],
            postToSites: { sheet = .share(clipId) },
            makeAgain: { format in
                sheet = LibrarySheet.makeAgain(summary, in: format, queue: queue, database: database)
            },
            saveToPhotos: { Task { await model.saveToPhotos(summary) } },
            showInFinder: {
                ClipSharing.showInFinder([summary.render(.video).map { AppInfo.fileURL(forLibraryPath: $0.path) }
                    ?? AppInfo.fileURL(forLibraryPath: summary.clip.folderPath)])
            },
            open: { ClipSharing.open(ClipSharing.videoURLs(of: [summary])) },
            openWindows: {},
            quickLook: { previewURL = previewURL == nil ? ClipSharing.videoURL(of: summary) : nil },
            delete: { model.delete(summary) })
    }
}
