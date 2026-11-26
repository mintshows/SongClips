import AVKit
import SwiftUI

/// Screen 6: every clip, with filters, search and a detail panel.
struct LibraryView: View {
    @Bindable var model: LibraryModel
    /// Opens New clip, for the empty library.
    var onNewClip: () -> Void

    @State private var showsDetail = true
    @State private var pendingDelete: ClipSummary?
    /// The Share screen or the Make screen, in a sheet.
    @State private var sheet: LibrarySheet?
    @State private var didOpenShareForTest = false
    @Environment(\.appDatabase) private var database

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18)]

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
        .navigationTitle("Library")
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search the library")
        .toolbar {
            ToolbarItem {
                if let selected = model.selected {
                    ClipShareLink(summary: selected) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .help("Share the selected clip")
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
                .disabled(model.isImporting)
                .help("Import the clips that the old scripts saved in iCloud Drive › SocialSongClips")
            }
            ToolbarItem {
                Button {
                    showsDetail.toggle()
                } label: {
                    Label("Details", systemImage: "sidebar.trailing")
                }
                .help("Show or hide the clip details")
            }
        }
        .inspector(isPresented: $showsDetail) {
            Group {
                if let summary = model.selected {
                    ClipDetailView(summary: summary, library: model, isSavingToPhotos: model.savingToPhotos.contains(summary.clip.id ?? -1),
                                   onSaveToPhotos: { Task { await model.saveToPhotos(summary) } },
                                   onPostToSites: { summary.clip.id.map { sheet = .share($0) } },
                                   onMakeAgain: { format in makeAgain(summary, in: format) },
                                   onDelete: { pendingDelete = summary })
                        .id(summary.clip.id)
                } else {
                    ContentUnavailableView("No clip selected", systemImage: "film",
                                           description: Text("Select a clip to see how it was made."))
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .sheet(item: $sheet) { sheetContent($0) }
        .focusedSceneValue(\.libraryActions, model.selected.map { summary in
            LibraryActions(summary: summary,
                           postToSites: { summary.clip.id.map { sheet = .share($0) } },
                           makeAgain: { makeAgain(summary, in: $0) },
                           saveToPhotos: { Task { await model.saveToPhotos(summary) } },
                           showInFinder: { reveal(summary) },
                           delete: { pendingDelete = summary })
        })
        #if DEBUG
        .task(id: model.selected?.clip.id) {
            // Test hook: -SCOpenShare YES opens the Share screen for the selected clip.
            guard UserDefaults.standard.bool(forKey: "SCOpenShare"), !didOpenShareForTest,
                  let id = model.selected?.clip.id else { return }
            didOpenShareForTest = true
            sheet = .share(id)
        }
        #endif
        .confirmationDialog("Delete this clip?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { summary in
            Button("Move to Trash", role: .destructive) { model.delete(summary) }
        } message: { summary in
            Text("The video, cover and links files of “\(summary.song.title)” go to the Trash. Posts on social media stay online.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.summaries.isEmpty {
            ContentUnavailableView {
                Label("No clips yet", systemImage: "square.grid.2x2")
            } description: {
                Text("The clips you make appear here.")
            } actions: {
                Button("Make a clip", action: onNewClip)
                    .buttonStyle(.borderedProminent)
            }
        } else {
            filterBar
            Divider()
            if model.visible.isEmpty {
                ContentUnavailableView("No clips here", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("No clip matches “\(model.filter.rawValue)”\(model.searchText.isEmpty ? "" : " and the search")."))
            } else {
                grid
            }
        }
    }

    private var filterBar: some View {
        HStack {
            // The segmented filters need about 530 points. In a narrow window they become a menu,
            // so the grid never pushes the sidebar or the detail panel out of the window.
            ViewThatFits(in: .horizontal) {
                filterPicker.pickerStyle(.segmented).fixedSize()
                filterPicker.pickerStyle(.menu).fixedSize()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var filterPicker: some View {
        Picker("Show", selection: $model.filter) {
            ForEach(LibraryFilter.allCases) { filter in
                Text("\(filter.rawValue) \(model.count(for: filter))").tag(filter)
            }
        }
        .labelsHidden()
    }

    private var grid: some View {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(model.visible, id: \.clip.id) { summary in
                        ClipCard(summary: summary, isSelected: summary.clip.id == model.selectedClipID,
                                 isPosting: model.posting.isWorking(clipId: summary.clip.id ?? -1))
                            .onTapGesture(count: 2) { reveal(summary) }
                            .onTapGesture { model.selectedClipID = summary.clip.id }
                            .contextMenu { menu(for: summary) }
                    }
                }
                .padding(20)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onTapGesture { model.selectedClipID = nil }
    }

    @ViewBuilder
    private func menu(for summary: ClipSummary) -> some View {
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
            Button("Copy the links post") { copy(caption) }
        }
        MakeAgainMenu(summary: summary) { format in makeAgain(summary, in: format) }
        Divider()
        Button("Delete Clip…", role: .destructive) { pendingDelete = summary }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: LibrarySheet) -> some View {
        if let database {
            NavigationStack {
                switch sheet {
                case .share(let clipId):
                    shareSheet(clipId, database: database)
                case .makeAgain(let draft, let style, let startsNow):
                    makeAgainSheet(draft, style: style, startsNow: startsNow, database: database)
                }
            }
            .frame(minWidth: 940, idealWidth: 1040, minHeight: 640, idealHeight: 720)
        }
    }

    private func shareSheet(_ clipId: Int64, database: AppDatabase) -> some View {
        ShareView(clipId: clipId, database: database, posting: model.posting)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { sheet = nil }
                }
            }
    }

    private func makeAgainSheet(_ draft: ClipDraft, style: ClipStyle, startsNow: Bool, database: AppDatabase) -> some View {
        MakeView(draft: draft, database: database, style: style, startsNow: startsNow,
                 onShare: { clipId in
                     model.selectedClipID = clipId
                     sheet = .share(clipId)
                 },
                 onDone: { clipId in
                     model.selectedClipID = clipId
                     sheet = nil
                 })
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { sheet = nil }
                        .help("Close the screen. A clip that is not finished is stopped.")
                }
            }
    }

    /// Opens the Make screen for the same part of the song. With a format, the clip starts at
    /// once in the style of the clip. Without one, the Style screen comes first.
    private func makeAgain(_ summary: ClipSummary, in format: ClipFormat?) {
        guard let draft = ClipDraft(remaking: summary) else { return }
        var style = summary.style
        if let format { style.format = format }
        sheet = .makeAgain(draft, style, startsNow: format != nil)
    }

    private func reveal(_ summary: ClipSummary) {
        let file = summary.render(.video).map { AppInfo.fileURL(forLibraryPath: $0.path) }
            ?? AppInfo.fileURL(forLibraryPath: summary.clip.folderPath)
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}

/// The sheet of the Library.
enum LibrarySheet: Identifiable {
    case share(Int64)
    /// A clip made again: the song part, the style to start with, and true to start at once.
    case makeAgain(ClipDraft, ClipStyle, startsNow: Bool)

    var id: String {
        switch self {
        case .share(let clipId): "share-\(clipId)"
        case .makeAgain(let draft, let style, let startsNow): "make-\(draft.hashValue)-\(style.hashValue)-\(startsNow)"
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

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// The cover image of a clip, or the iTunes artwork, or a placeholder.
struct ClipCover: View {
    var summary: ClipSummary

    private var url: URL? {
        if let cover = summary.render(.cover) { return AppInfo.fileURL(forLibraryPath: cover.path) }
        return summary.song.artworkURL.flatMap(URL.init(string:))
    }

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
                .overlay(Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.tertiary))
        }
    }
}

private struct ClipCard: View {
    var summary: ClipSummary
    var isSelected: Bool
    var isPosting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ClipCover(summary: summary)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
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
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.song.title).font(.headline).lineLimit(1)
                Text(summary.song.artist).foregroundStyle(.secondary).lineLimit(1)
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
                .foregroundStyle(.tertiary)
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

private struct ClipDetailView: View {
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

    @State private var player: AVPlayer?

    var body: some View {
        if scrolls {
            ScrollView { details }
        } else {
            details
        }
    }

    private var details: some View {
            VStack(alignment: .leading, spacing: 18) {
                preview
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.song.title).font(.title3.bold())
                    Text("\(summary.song.artist) · \(summary.clip.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(.secondary)
                }

                section("How it was made") {
                    row("Source", sourceText)
                    row("Clip", clipText)
                    row("Look", lookText)
                    row("Files", filesText)
                }

                section("Posts") {
                    PostHistoryList(summary: summary, library: library, onOpenShare: onPostToSites)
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
                        Label("Delete Clip…", systemImage: "trash")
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
        if player != nil {
            PlayerView(player: player)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxHeight: 420)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            ClipCover(summary: summary)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var aspectRatio: CGFloat {
        guard let video = summary.render(.video), let w = video.width, let h = video.height, h > 0 else { return 9 / 16 }
        return CGFloat(w) / CGFloat(h)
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
