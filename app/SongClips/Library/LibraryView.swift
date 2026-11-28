import AVKit
import QuickLook
import SwiftUI

/// Screen 6: every clip, with filters, search and a detail panel.
struct LibraryView: View {
    @Bindable var model: LibraryModel
    /// Opens New clip, for the empty library.
    var onNewClip: () -> Void

    @Environment(\.openWindow) private var openWindow
    /// The Share screen or the Make screen, in a sheet.
    @State private var sheet: LibrarySheet?
    @State private var didOpenShareForTest = false
    /// The video that Quick Look shows. Nil when Quick Look is closed.
    @State private var previewURL: URL?
    @FocusState private var gridFocused: Bool
    @State private var gridWidth: CGFloat = 800
    /// The letters typed for type-to-select, and when the last one came.
    @State private var typed = ""
    @State private var typedAt = Date.distantPast
    @Environment(\.appDatabase) private var database
    @Environment(\.renderQueue) private var queue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// All tiles have the same width, and each row starts at the top.
    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18, alignment: .top)]

    /// True when the Library has no clips and no clip renders now. Then the empty state shows.
    private var libraryIsEmpty: Bool { model.summaries.isEmpty && renderingJobs.isEmpty }

    /// True when the toolbar button opens and closes the detail panel: a clip is selected.
    private var canToggleDetail: Bool {
        LibraryInspector.canToggle(hasSelection: !model.selection.isEmpty, libraryIsEmpty: libraryIsEmpty)
    }

    /// The detail panel shows only while a clip is selected, as the user set it with the button.
    private var detailPresented: Binding<Bool> {
        Binding(get: {
                    LibraryInspector.isPresented(userShows: model.showsInspector, hasSelection: !model.selection.isEmpty,
                                                 libraryIsEmpty: libraryIsEmpty)
                },
                set: { if canToggleDetail { model.showsInspector = $0 } })
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage {
                ErrorBanner(message: message) { model.dismissError() }
            }
            if let notice = model.notice {
                InfoBanner(message: notice.text, systemImage: notice.systemImage) { model.dismissNotice() }
            }
            content
        }
        .navigationTitle(model.filter == .all ? "Library" : model.filter.title)
        .navigationSubtitle(LibraryFilter.countText(model.count(for: model.filter)))
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search the library")
        .toolbar {
            ToolbarItem {
                if !ClipSharing.videoURLs(of: model.selectedSummaries).isEmpty {
                    ClipsShareLink(summaries: model.selectedSummaries) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .help(model.selection.count > 1 ? "Share the selected clips" : "Share the selected clip")
                } else {
                    Button {} label: { Label("Share", systemImage: "square.and.arrow.up") }
                        .disabled(true)
                }
            }
            ToolbarItem {
                Button {
                    Task { await model.importOldClips() }
                } label: {
                    Label("Import Old Clips", systemImage: "square.and.arrow.down")
                }
                .accessibilityLabel("Import Old Clips")
                .disabled(!LibraryModel.canImportOldClips(isImporting: model.isImporting,
                                                          newClipCount: model.newOldClipCount))
                .help(LibraryModel.importOldClipsHelp(isImporting: model.isImporting,
                                                      newClipCount: model.newOldClipCount))
            }
            ToolbarItem {
                Button {
                    model.showsInspector.toggle()
                } label: {
                    Label("Details", systemImage: "sidebar.trailing")
                }
                .help(canToggleDetail ? "Show or hide the clip details" : "Select a clip to see its details")
                .disabled(!canToggleDetail)
            }
        }
        .inspector(isPresented: detailPresented) {
            Group {
                if let summary = model.selected {
                    ClipDetailView(summary: summary, library: model, isSavingToPhotos: model.savingToPhotos.contains(summary.clip.id ?? -1),
                                   onSaveToPhotos: { Task { await model.saveToPhotos(summary) } },
                                   onPostToSites: { summary.clip.id.map { sheet = .share($0) } },
                                   onMakeAgain: { format in makeAgain(summary, in: format) },
                                   onDelete: { model.delete(summary) },
                                   previewHeightFraction: 0.45)
                        .id(summary.clip.id)
                } else if model.selection.count > 1 {
                    MultipleClipsView(summaries: model.selectedSummaries, actions: libraryActions)
                } else {
                    ContentUnavailableView("No clip selected", systemImage: "film",
                                           description: Text("Select a clip to see how it was made.")
                                               .foregroundStyle(.secondary))
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .sheet(item: $sheet) { LibrarySheetView(sheet: $0, posting: model.posting) { sheet = nil } }
        .focusedSceneValue(\.libraryActions, libraryActions)
        .task(id: model.summaries.count) {
            // The Import Old Clips button is off when the old folder has no new clips. A deleted
            // clip can be imported again, so the count follows the number of clips.
            // Not while unit tests run: they must not read the real iCloud Drive folder.
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            await model.countOldClips()
        }
        .quickLookPreview($previewURL, in: ClipSharing.videoURLs(of: model.selectedSummaries))
        #if DEBUG
        .task(id: model.summaries.count) {
            // Test hooks: -SCSelectCount 3 selects the first three clips. -SCQuickLook YES then
            // opens Quick Look.
            let count = UserDefaults.standard.integer(forKey: "SCSelectCount")
            guard count > 0, model.visibleIDs.count >= count, model.selection.count != count else { return }
            try? await Task.sleep(for: .seconds(1))
            model.click(model.visibleIDs[0])
            model.click(model.visibleIDs[count - 1], extending: true)
            if UserDefaults.standard.bool(forKey: "SCQuickLook") {
                try? await Task.sleep(for: .seconds(1))
                toggleQuickLook()
            }
        }
        .task(id: model.selected?.clip.id) {
            // Test hook: -SCOpenShare YES opens the Share screen for the selected clip.
            guard UserDefaults.standard.bool(forKey: "SCOpenShare"), !didOpenShareForTest,
                  let id = model.selected?.clip.id else { return }
            didOpenShareForTest = true
            sheet = .share(id)
        }
        #endif
        .registersUndo(in: [model])
    }

    /// The jobs that show as cards at the start of the grid: running, waiting and failed.
    private var renderingJobs: [RenderJob] {
        guard model.searchText.isEmpty else { return [] }
        return (queue?.jobs ?? []).filter { ($0.isActive || $0.errorMessage != nil) && model.filter.includes($0) }
    }

    @ViewBuilder
    private var content: some View {
        if libraryIsEmpty {
            ContentUnavailableView {
                Label("No clips yet", systemImage: "square.grid.2x2")
            } description: {
                Text("Make a Clip finds a song and opens the editor.\nThe clips you make appear here.")
                    .foregroundStyle(.secondary)
            } actions: {
                Button("Make a Clip", action: onNewClip)
                    .buttonStyle(.borderedProminent)
            }
        } else {
            if model.visible.isEmpty && renderingJobs.isEmpty {
                ContentUnavailableView("No clips here", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("No clip is in “\(model.filter.title)”\(model.searchText.isEmpty ? "" : " and the search")."))
            } else {
                grid
            }
        }
    }

    /// The number of columns of the grid, for the up and down arrow keys. It follows the rule
    /// of the adaptive grid: as many columns of 170 points as fit, with 18 points between them.
    private var columnCount: Int {
        max(1, Int((gridWidth - 40 + 18) / (170 + 18)))
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 22) {
                    if let queue {
                        ForEach(renderingJobs) { job in
                            RenderingCard(job: job, queue: queue)
                        }
                    }
                    ForEach(model.visible, id: \.clip.id) { summary in
                        let id = summary.clip.id ?? -1
                        ClipCard(summary: summary, isSelected: model.selection.contains(id),
                                 isPosting: model.posting.isWorking(clipId: id))
                            .id(id)
                            .onTapGesture(count: 2) {
                                // As Finder: a double-click opens the item, here in its own window.
                                model.selectedClipID = id
                                openWindow(id: AppInfo.clipWindowID, value: id)
                            }
                            .onTapGesture {
                                let flags = NSEvent.modifierFlags
                                model.click(id, toggling: flags.contains(.command), extending: flags.contains(.shift))
                                gridFocused = true
                            }
                            .onDrag {
                                ClipSharing.dragItem(for: summary, allFiles: NSEvent.modifierFlags.contains(.option))
                            }
                            .contextMenu {
                                if model.selection.count > 1, model.selection.contains(id) {
                                    MultipleClipsMenu(summaries: model.selectedSummaries, actions: libraryActions)
                                } else {
                                    menu(for: summary)
                                }
                            }
                    }
                }
                .padding(20)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onTapGesture {
                model.selection = []
                gridFocused = true
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
            .focusable()
            .focused($gridFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { press in
                let move: LibraryModel.Move = switch press.key {
                case .leftArrow: .left
                case .rightArrow: .right
                case .upArrow: .up
                default: .down
                }
                model.move(move, columns: columnCount, extending: press.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(.return) {
                guard !model.selection.isEmpty else { return .ignored }
                openWindows(model.selectedSummaries)
                return .handled
            }
            .onKeyPress(.space) {
                toggleQuickLook()
                return .handled
            }
            .onKeyPress(characters: .alphanumerics, phases: .down) { press in
                if press.modifiers == .command, press.characters.lowercased() == "a" {
                    model.selectAll()
                    return .handled
                }
                guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
                // Letters typed less than a second apart make one word, as in Finder.
                let now = Date()
                typed = now.timeIntervalSince(typedAt) < 1 ? typed + press.characters : press.characters
                typedAt = now
                model.typeSelect(typed)
                return .handled
            }
            .onChange(of: model.cursorID) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            }
            .onAppear { gridFocused = true }
        }
    }

    /// Opens Quick Look on the first selected video, or closes it.
    private func toggleQuickLook() {
        if previewURL != nil {
            previewURL = nil
        } else {
            previewURL = ClipSharing.videoURLs(of: model.selectedSummaries).first
        }
    }

    /// The actions for the selected clips, for the menu bar, the context menu and the detail panel.
    private var libraryActions: LibraryActions? {
        let summaries = model.selectedSummaries
        guard !summaries.isEmpty else { return nil }
        let single = summaries.count == 1 ? summaries[0] : nil
        return LibraryActions(
            summaries: summaries,
            postToSites: { single?.clip.id.map { sheet = .share($0) } },
            makeAgain: { format in single.map { makeAgain($0, in: format) } },
            saveToPhotos: { Task { for summary in summaries { await model.saveToPhotos(summary) } } },
            showInFinder: { reveal(summaries) },
            open: { ClipSharing.open(ClipSharing.videoURLs(of: summaries)) },
            openWindows: { openWindows(summaries) },
            quickLook: toggleQuickLook,
            delete: { model.delete(summaries) })
    }

    /// The actions of the Library menu for one clip, and the share actions.
    @ViewBuilder
    private func menu(for summary: ClipSummary) -> some View {
        Button("Open in New Window") { openWindows([summary]) }
        Button("Open Video") { ClipSharing.open(ClipSharing.videoURLs(of: [summary])) }
            .disabled(ClipSharing.videoURL(of: summary) == nil)
        Button("Quick Look") {
            model.selectedClipID = summary.clip.id
            previewURL = ClipSharing.videoURL(of: summary)
        }
        .disabled(ClipSharing.videoURL(of: summary) == nil)
        Divider()
        Button("Post to Sites…") { summary.clip.id.map { sheet = .share($0) } }
        ClipShareMenuItems(summary: summary)
        Divider()
        Button("Save to Photos") { Task { await model.saveToPhotos(summary) } }
        let retry = model.retrySites(summary)
        if !retry.isEmpty {
            Button(retry.count == 1 ? "Retry the \(retry[0].name) Post" : "Retry \(retry.count) Posts") {
                Task { await model.retryAll(summary) }
            }
        }
        if let caption = summary.clip.caption, !caption.isEmpty {
            Button("Copy the Links Post") { copy(caption) }
        }
        MakeAgainMenu(summary: summary) { format in makeAgain(summary, in: format) }
        Divider()
        Button("Delete Clip", role: .destructive) { model.delete(summary) }
    }

    /// Opens each clip in its own window. A clip with an open window comes to the front.
    private func openWindows(_ summaries: [ClipSummary]) {
        for id in summaries.compactMap(\.clip.id) {
            openWindow(id: AppInfo.clipWindowID, value: id)
        }
    }

    /// Makes the same part of the song again. With a format, the clip goes to the render queue at
    /// once. Without one, the Style screen opens in a sheet.
    private func makeAgain(_ summary: ClipSummary, in format: ClipFormat?) {
        sheet = LibrarySheet.makeAgain(summary, in: format, queue: queue, database: database)
    }

    private func reveal(_ summaries: [ClipSummary]) {
        let files = summaries.map { summary in
            summary.render(.video).map { AppInfo.fileURL(forLibraryPath: $0.path) }
                ?? AppInfo.fileURL(forLibraryPath: summary.clip.folderPath)
        }
        ClipSharing.showInFinder(files)
    }
}

/// The sheet of the Library.
enum LibrarySheet: Identifiable {
    case share(Int64)
    /// A clip made again in another style: the song part and the style to start with.
    case makeAgain(ClipDraft, ClipStyle)

    var id: String {
        switch self {
        case .share(let clipId): "share-\(clipId)"
        case .makeAgain(let draft, let style): "make-\(draft.hashValue)-\(style.hashValue)"
        }
    }
}

extension LibrarySheet {
    /// Makes the same part of the song again. With a format, the clip goes to the render queue at
    /// once in the style of the clip (issue #69), and there is no sheet. Without one, the Style
    /// screen comes first: the sheet to show.
    @MainActor
    static func makeAgain(_ summary: ClipSummary, in format: ClipFormat?,
                          queue: RenderQueue?, database: AppDatabase?) -> LibrarySheet? {
        guard let draft = ClipDraft(remaking: summary) else { return nil }
        var style = summary.style
        guard let format else { return .makeAgain(draft, style) }
        style.format = format
        guard let queue, let database else { return nil }
        RenderNotifications.requestPermission()
        queue.start(draft: draft, style: style, lyrics: MakeModel.lyricLines(for: draft, database: database),
                    artworkURL: summary.song.artworkURL.flatMap(URL.init(string:)))
        return nil
    }
}

/// The content of a Library sheet: the Share screen, or the Style screen to make a clip again.
struct LibrarySheetView: View {
    var sheet: LibrarySheet
    var posting: PostingCenter
    var dismiss: () -> Void
    @Environment(\.appDatabase) private var database

    var body: some View {
        if let database {
            NavigationStack {
                switch sheet {
                case .share(let clipId):
                    // The Share screen has its own Done button in its footer.
                    ShareView(clipId: clipId, database: database, posting: posting, onDone: dismiss)
                case .makeAgain(let draft, let style):
                    MakeView(draft: draft, database: database, style: style, isRemake: true) { _ in dismiss() }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel", action: dismiss)
                            }
                        }
                }
            }
            .frame(minWidth: 940, idealWidth: 1040, minHeight: 640, idealHeight: 720)
        }
    }
}

/// "Make Again": a copy in each other format, or the Style screen (issue #23).
struct MakeAgainMenu: View {
    var summary: ClipSummary
    /// Nil opens the Style screen.
    var action: (ClipFormat?) -> Void

    var body: some View {
        Menu {
            ForEach(ClipFormat.allCases.filter { $0 != summary.style.format }) { format in
                Button("\(format.label) Copy") { action(format) }
            }
            Divider()
            Button("In Another Style…") { action(nil) }
        } label: {
            Label("Make Again", systemImage: "arrow.trianglehead.2.clockwise")
        }
        .disabled(ClipDraft(remaking: summary) == nil)
        .help(ClipDraft(remaking: summary) == nil
              ? "This clip has no source video, so the app cannot cut the audio again."
              : "Make a new clip from the same part of the song, in another size or style")
    }
}

/// The detail panel when more than one clip is selected (issue #68).
private struct MultipleClipsView: View {
    var summaries: [ClipSummary]
    var actions: LibraryActions?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(summaries.prefix(9), id: \.clip.id) { summary in
                        ClipCover(summary: summary)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(summaries.count) Clips Selected").font(.title3.bold())
                    Text(summaries.map(\.song.title).joined(separator: ", "))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ClipsShareLink(summaries: summaries) {
                        Label("Share…", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        ClipSharing.copyFiles(ClipSharing.videoURLs(of: summaries))
                    } label: {
                        Label("Copy Videos", systemImage: "doc.on.doc")
                    }
                    Button { actions?.saveToPhotos() } label: {
                        Label("Save to Photos", systemImage: "photo.on.rectangle.angled")
                    }
                    Button { actions?.showInFinder() } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    Button(role: .destructive) { actions?.delete() } label: {
                        Label(LibraryModel.deleteName(count: summaries.count), systemImage: "trash")
                    }
                }
                Text("Post to Sites and Make Again work on one clip at a time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }
}

/// The context menu when more than one clip is selected.
private struct MultipleClipsMenu: View {
    var summaries: [ClipSummary]
    var actions: LibraryActions?

    var body: some View {
        Button("Open \(summaries.count) Clips in New Windows") { actions?.openWindows() }
        Button("Open \(summaries.count) Videos") { actions?.open() }
        Button("Quick Look") { actions?.quickLook() }
        Divider()
        ClipsShareLink(summaries: summaries) { Text("Share") }
        Button("Copy Videos") { ClipSharing.copyFiles(ClipSharing.videoURLs(of: summaries)) }
        Button("Show in Finder") { actions?.showInFinder() }
        Divider()
        Button("Save to Photos") { actions?.saveToPhotos() }
        Divider()
        Button(LibraryModel.deleteName(count: summaries.count), role: .destructive) { actions?.delete() }
    }
}

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// The cover image of a clip, or the iTunes artwork, or a placeholder.
struct ClipCover: View {
    var summary: ClipSummary
    /// Fill crops the image to the frame. Fit shows all of the image.
    var contentMode: ContentMode = .fill

    private var url: URL? {
        if let cover = summary.render(.cover) { return AppInfo.fileURL(forLibraryPath: cover.path) }
        return summary.song.artworkURL.flatMap(URL.init(string:))
    }

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: contentMode)
        } placeholder: {
            Rectangle().fill(.quaternary)
                .overlay(Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.tertiary))
        }
    }
}

/// The square frame of a grid tile. The art fills it and is cropped to the square, so every
/// tile has the same size, and the captions of a row stay on one line. A tall cover (the frame
/// of a vertical video, for an old clip without a cover image) fills the tile too.
private struct TileFrame<Art: View>: View {
    @ViewBuilder var art: Art

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { art }
            .background(.quaternary.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            // The cropped part of the art does not take clicks.
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// The caption of a grid tile: the title in up to two lines, and the rows under it.
/// The rows stay directly under the title. The space for a second title line is kept below
/// the last row, so all tiles of a grid row have the same height.
private struct TileCaption<Rows: View>: View {
    var title: String
    @ViewBuilder var rows: Rows

    var body: some View {
        ZStack(alignment: .topLeading) {
            // A hidden copy with two title lines gives the height of the caption.
            caption(reservesSpace: true)
                .hidden()
                .accessibilityHidden(true)
            caption(reservesSpace: false)
        }
    }

    private func caption(reservesSpace: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).lineLimit(2, reservesSpace: reservesSpace)
            rows
        }
    }
}

/// A clip that renders now, waits, or failed (issue #69): the artwork with a progress ring.
private struct RenderingCard: View {
    var job: RenderJob
    var queue: RenderQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TileFrame {
                AsyncImage(url: job.artworkURL) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
            }
            .overlay(.black.opacity(0.45))
            .overlay {
                if job.errorMessage != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                } else {
                    ProgressRing(progress: job.progress, lineWidth: 5)
                        .frame(width: 56, height: 56)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            // The same caption as the clip tiles: the rows stay under the title.
            TileCaption(title: job.title) {
                Text(job.artist).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    if job.errorMessage != nil {
                        ErrorText("Not made")
                        Button("Try Again") { queue.tryAgain(job) }
                            .buttonStyle(.link)
                    } else {
                        // The same text as the job list: the step and the share of the whole job, as the ring.
                        Text(job.progressText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button("Cancel") { queue.cancel(job) }
                            .buttonStyle(.link)
                    }
                }
                .font(.caption)
            }
        }
        .help(job.errorMessage ?? "This clip renders in the background.")
        .accessibilityElement(children: .combine)
    }
}

private struct ClipCard: View {
    var summary: ClipSummary
    var isSelected: Bool
    var isPosting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TileFrame { ClipCover(summary: summary) }
                .overlay(alignment: .bottomTrailing) {
                    Text("\(Int(summary.clip.lengthSeconds.rounded())) s")
                        .font(.caption.monospacedDigit().bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(6)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 3)
                        .padding(-4)
                }
            TileCaption(title: summary.song.title) {
                // The part of the song tells apart the clips of one song.
                HStack(spacing: 6) {
                    Text(summary.song.artist).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(summary.clip.rangeText())
                        .monospacedDigit()
                        .layoutPriority(1)
                        .accessibilityLabel(summary.clip.rangeText(separator: " to "))
                }
                .foregroundStyle(.secondary)
                PostStateLabel(summary: summary, isPosting: isPosting)
                    .font(.caption)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

struct PostStateLabel: View {
    var summary: ClipSummary
    /// True while the app posts or deletes a post of the clip.
    var isPosting = false

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(isPosting ? "Posting…" : summary.postStateText)
            Text("· \(summary.clip.createdAt.formatted(.relative(presentation: .named)))")
        }
        .foregroundStyle(.secondary)
    }

    private var color: Color {
        if isPosting { return .accentColor }
        return switch summary.postState {
        case .notPosted: .gray
        case .posted: .green
        case .needsAttention: .orange
        }
    }
}

struct InfoBanner: View {
    var message: String
    var systemImage: String
    var onDismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: systemImage).foregroundStyle(.tint)
            Text(message).textSelection(.enabled)
            Spacer()
            Button("OK", action: onDismiss)
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.1))
    }
}

struct ErrorBanner: View {
    var message: String
    var onDismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).textSelection(.enabled)
            Spacer()
            Button("OK", action: onDismiss)
        }
        .padding(10)
        .background(.orange.opacity(0.12))
    }
}

// MARK: - Detail

#if DEBUG
/// Test hook: `-SCSnapshotDetail /path/out.png` draws the detail panel of the newest clip
/// off screen (the video player stays empty in this picture).
@MainActor
func debugSnapshotDetail(_ summary: ClipSummary) {
    guard let path = UserDefaults.standard.string(forKey: "SCSnapshotDetail") else { return }
    let renderer = ImageRenderer(content: ClipDetailView(summary: summary, onDelete: {}, scrolls: false)
        .frame(width: 320, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor)))
    renderer.scale = 2
    if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
       let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(filePath: path))
    }
}
#endif

/// The details of one clip: in the Library detail panel and in a clip window.
struct ClipDetailView: View {
    var summary: ClipSummary
    /// Nil in the debug picture.
    var library: LibraryModel?
    var isSavingToPhotos = false
    var onSaveToPhotos: () -> Void = {}
    var onPostToSites: () -> Void = {}
    var onMakeAgain: (ClipFormat?) -> Void = { _ in }
    var onDelete: () -> Void
    /// False for the debug picture: ImageRenderer cannot draw a ScrollView.
    var scrolls = true
    /// The highest the video can be. A clip window gives it more room.
    var previewMaxHeight: CGFloat = 420
    /// The part of the pane height that the video can use, or nil for no limit. The limit keeps
    /// the title and the posts in view: in the Library detail panel and in a clip window.
    var previewHeightFraction: CGFloat?
    var placement = Placement.panel

    /// Where the details show.
    enum Placement {
        /// The Library detail panel. The video has the inline AVKit controls.
        case panel
        /// A clip window. The play button, the scrubber and the time stay under the video, with
        /// the width of the video. The details have one readable width, centered under it.
        case window
    }

    @State private var player: AVPlayer?
    @State private var paneHeight: CGFloat = 0

    /// The width of the column in a clip window: the width of the video, but 360 to 480 points,
    /// so the text stays easy to read. A tall video is centered in the column.
    static func windowColumnWidth(videoAspectRatio: CGFloat, maxVideoHeight: CGFloat) -> CGFloat {
        max(windowPreviewWidth(videoAspectRatio: videoAspectRatio, maxVideoHeight: maxVideoHeight), 360)
    }

    /// The width of the video and of the play controls under it in a clip window. The video is
    /// at most `maxVideoHeight` high and at most as wide as the widest column.
    nonisolated static func windowPreviewWidth(videoAspectRatio: CGFloat, maxVideoHeight: CGFloat) -> CGFloat {
        min((maxVideoHeight * videoAspectRatio).rounded(.down), 480)
    }

    var body: some View {
        if scrolls {
            // The scroll view fills the window, so the toolbar background runs the full width.
            ScrollView {
                switch placement {
                case .panel:
                    details
                case .window:
                    details
                        .frame(maxWidth: Self.windowColumnWidth(videoAspectRatio: player == nil ? 1 : aspectRatio,
                                                                maxVideoHeight: previewHeightLimit) + 32)
                        .frame(maxWidth: .infinity)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
            .bottomScrollCue()
        } else {
            details
        }
    }

    /// The highest the preview can be in this pane.
    private var previewHeightLimit: CGFloat {
        ClipDetailView.previewHeightLimit(maximum: previewMaxHeight, paneHeight: paneHeight,
                                          fraction: previewHeightFraction)
    }

    /// The smaller of the maximum and the fraction of the pane height. A pane height of zero
    /// is not known yet, so then the maximum applies.
    nonisolated static func previewHeightLimit(maximum: CGFloat, paneHeight: CGFloat, fraction: CGFloat?) -> CGFloat {
        guard let fraction, paneHeight > 0 else { return maximum }
        return min(maximum, (paneHeight * fraction).rounded())
    }

    private var details: some View {
            VStack(alignment: .leading, spacing: placement == .window ? 14 : 18) {
                preview
                // A clip window has the title and the artist in its title bar.
                if placement == .panel {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(summary.song.title).font(.title3.bold())
                        Text("\(summary.song.artist) · \(madeText)")
                            .foregroundStyle(.secondary)
                    }
                }

                // The posts come first: a failed post and its next step stay in view in a short pane.
                section("Posts") {
                    PostHistoryList(summary: summary, library: library, onOpenShare: onPostToSites)
                }

                section("How it was made") {
                    if placement == .window { row("Made", madeText) }
                    row("Source", sourceText)
                    row("Clip", clipText)
                    row("Look", lookText)
                    row("Files", filesText)
                }

                if summary.clip.caption?.isEmpty == false || !summary.clipLinks.urls.isEmpty {
                    section("Links post") {
                        LinksPostEditor(summary: summary)
                            .id(summary.clip.id)
                    }
                }

                section("Share") {
                    Button(action: onPostToSites) {
                        Label("Post to Sites…", systemImage: "paperplane")
                    }
                    .help("Write the caption and post the clip to Bluesky, Mastodon, X and other sites")
                    ClipShareButtons(summary: summary)
                }

                section("Do more") {
                    MakeAgainMenu(summary: summary, action: onMakeAgain)
                        .fixedSize()
                    Button(action: onSaveToPhotos) {
                        Label(isSavingToPhotos ? "Adding to Photos…" : "Save to Photos",
                              systemImage: "photo.on.rectangle.angled")
                    }
                    .disabled(isSavingToPhotos)
                    Button(role: .destructive, action: onDelete) {
                        Label("Delete Clip", systemImage: "trash")
                    }
                }

                Text("The library keeps the recipe for each clip, so the app can make it again in any style or size.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        .onAppear {
            if let video = summary.render(.video) {
                player = AVPlayer(url: AppInfo.fileURL(forLibraryPath: video.path))
            }
        }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder
    private var preview: some View {
        if let player {
            VStack(spacing: 8) {
                PlayerView(player: player, showsControls: placement == .panel)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    // In a clip window, the column width sets the video size, within the height limit.
                    .frame(maxHeight: previewHeightLimit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                if placement == .window {
                    PlayerControls(player: player, fallbackDuration: summary.clip.lengthSeconds)
                }
            }
            // In a clip window, the controls sit under the video with the width of the video.
            .frame(width: placement == .window
                   ? Self.windowPreviewWidth(videoAspectRatio: aspectRatio, maxVideoHeight: previewHeightLimit)
                   : nil)
            .frame(maxWidth: .infinity)
        } else {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { ClipCover(summary: summary) }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .frame(maxHeight: previewHeightLimit)
                .frame(maxWidth: .infinity)
        }
    }

    private var aspectRatio: CGFloat {
        guard let video = summary.render(.video), let w = video.width, let h = video.height, h > 0 else { return 9 / 16 }
        return CGFloat(w) / CGFloat(h)
    }

    private var madeText: String {
        summary.clip.createdAt.formatted(date: .abbreviated, time: .shortened)
    }

    private var sourceText: String {
        guard let source = summary.source else { return "Unknown" }
        return [source.title, source.channel].compactMap { $0 }.joined(separator: " · ")
    }

    private var clipText: String {
        let clip = summary.clip
        var text = "\(formatTenths(clip.startSeconds)) to \(formatTenths(clip.startSeconds + clip.lengthSeconds))"
        var fades = [String]()
        if clip.fadeIn > 0 { fades.append("fade in") }
        if clip.fadeOut > 0 { fades.append("fade out") }
        if !fades.isEmpty { text += " · " + fades.joined(separator: ", ") }
        return text
    }

    private var lookText: String {
        guard let format = summary.format.flatMap(ClipFormat.init(rawValue:)) else {
            return "\(summary.format ?? "Unknown size") · Album art"
        }
        let style = summary.style
        var parts = [format.label, style.layout.label]
        if style.usesOwnCover { parts.append("Your image as cover art") }
        if style.layout != .typeOnly || style.background != .blurredArt { parts.append(style.background.label) }
        if style.layout.usesArtSize && style.artSize != .medium { parts.append("Art \(style.artSize.label)") }
        if style.font != .sans { parts.append(style.font.label) }
        if style.progressBar { parts.append("Progress bar, \(style.highlight.label)") }
        if style.lyrics != .none { parts.append("Lyrics: \(style.lyrics.label)") }
        return parts.joined(separator: " · ")
    }

    private var filesText: String {
        let names: [Render.Kind: String] = [.video: "Video", .cover: "Cover", .links: "Links"]
        let parts = summary.renders.map { render in
            var text = names[render.kind] ?? render.kind.rawValue
            if let bytes = render.bytes {
                text += " " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            return text
        }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.bold()).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 56, alignment: .leading)
            Text(value).textSelection(.enabled)
        }
        .font(.callout)
    }
}
