import AVKit
import SwiftUI

/// The Library tab of the iPhone (#207): the clips that render now, then the clips in the
/// library, newest first. It uses `LibraryModel` and `RenderQueue`, as the Mac Library does.
struct LibraryScreen: View {
    let database: AppDatabase
    let posting: PostingCenter
    let queue: RenderQueue

    /// The clip to show, for example after a tap on a notification.
    @Binding var openClip: Int64?
    @State private var model: LibraryModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    LibraryList(model: model, queue: queue)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Library")
            .navigationDestination(item: $openClip) { id in
                if let model { ClipScreen(clipId: id, model: model) }
            }
        }
        .task {
            if model == nil { model = LibraryModel(database: database, posting: posting) }
            #if DEBUG
            // Test hook: -SCOpenClip <id> opens that clip at launch.
            let id = Int64(UserDefaults.standard.integer(forKey: "SCOpenClip"))
            if id > 0 { openClip = id }
            #endif
            await model?.observe()
        }
    }
}

private struct LibraryList: View {
    @Bindable var model: LibraryModel
    let queue: RenderQueue

    private var jobs: [RenderJob] { queue.jobs.filter { $0.clipId == nil }.reversed() }

    var body: some View {
        List {
            if !jobs.isEmpty {
                Section("Making") {
                    ForEach(jobs) { job in
                        JobRow(job: job, queue: queue)
                    }
                }
            }
            if let notice = model.notice {
                Section {
                    Label(notice.text, systemImage: notice.systemImage)
                        .font(.callout)
                }
            }
            if let error = model.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Button("OK") { model.dismissError() }
                }
            }
            Section {
                ForEach(model.visible, id: \.clip.id) { summary in
                    NavigationLink {
                        ClipScreen(clipId: summary.clip.id ?? 0, model: model)
                    } label: {
                        ClipRow(summary: summary)
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { model.delete(summary) }
                    }
                }
            } header: {
                if !model.visible.isEmpty { Text(LibraryFilter.all.title) }
            }
        }
        .overlay {
            if model.summaries.isEmpty && jobs.isEmpty {
                ContentUnavailableView("No Clips Yet", systemImage: "film.stack",
                                       description: Text("Make a clip in the New Clip tab. It shows here when it is done."))
            } else if model.visible.isEmpty && !model.searchText.isEmpty {
                ContentUnavailableView.search(text: model.searchText)
            }
        }
        .searchable(text: $model.searchText, prompt: "Song, artist or album")
    }
}

/// A clip that renders now, or that did not render.
private struct JobRow: View {
    let job: RenderJob
    let queue: RenderQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading) {
                    Text(job.title).font(.body.weight(.medium))
                    Text(job.artist).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if job.isActive {
                    Button("Cancel", role: .cancel) { queue.cancel(job) }
                        .buttonStyle(.borderless)
                } else {
                    Button("Try Again") { queue.tryAgain(job) }
                        .buttonStyle(.borderless)
                    Button("Remove", systemImage: "xmark") { queue.remove(job) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            if job.isActive {
                ProgressView(value: job.progress)
                Text(job.progressText).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(job.errorMessage ?? job.stateText).font(.caption).foregroundStyle(.red)
            }
        }
    }
}

/// A clip in the library: the cover, the song, the part of the song, the format and the post state.
private struct ClipRow: View {
    var summary: ClipSummary

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(summary: summary)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.song.title).font(.body.weight(.medium)).lineLimit(1)
                Text(summary.song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text([summary.clip.rangeText(), summary.format ?? "", summary.postStateText]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// The cover of the clip, from its folder in the library.
struct CoverImage: View {
    var summary: ClipSummary

    var body: some View {
        Group {
            if let path = summary.render(.cover)?.path,
               let image = UIImage(contentsOfFile: AppInfo.fileURL(forLibraryPath: path).path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// One clip: the video, its details, Share, Save to Photos and Delete. Phase 4 adds the posts.
struct ClipScreen: View {
    let clipId: Int64
    let model: LibraryModel

    @State private var player: AVPlayer?
    @State private var confirmsDelete = false
    @State private var sharesClip = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appDatabase) private var database

    private var summary: ClipSummary? { model.summaries.first { $0.clip.id == clipId } }

    var body: some View {
        if let summary {
            List {
                Section {
                    if let player {
                        VideoPlayer(player: player)
                            .aspectRatio(summary.aspectRatio, contentMode: .fit)
                            .frame(maxHeight: 460)
                            .frame(maxWidth: .infinity)
                            .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    PostSongClipButton { sharesClip = true }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                Section("Posts") {
                    PostHistoryList(summary: summary, library: model) { sharesClip = true }
                }
                Section {
                    LabeledContent("Song", value: summary.song.title)
                    LabeledContent("Artist", value: summary.song.artist)
                    if let album = summary.song.album { LabeledContent("Album", value: album) }
                    LabeledContent("Part", value: summary.clip.rangeText())
                    LabeledContent("Format", value: summary.style.format.label)
                    LabeledContent("Made", value: summary.clip.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Posts", value: summary.postStateText)
                }
                Section {
                    if let video = videoURL(summary) {
                        ShareLink(item: video) {
                            Label("Share Video", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        Task { await model.saveToPhotos(summary) }
                    } label: {
                        Label(model.savingToPhotos.contains(clipId) ? "Saving to Photos…" : "Save to Photos",
                              systemImage: "photo.on.rectangle.angled")
                    }
                    .disabled(model.savingToPhotos.contains(clipId))
                    Button("Delete Clip", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                }
                if let notice = model.notice {
                    Section { Text(notice.text).font(.callout) }
                }
            }
            .navigationTitle(summary.song.title)
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Delete this clip?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete Clip", role: .destructive) {
                    model.delete(summary)
                    dismiss()
                }
            }
            .task(id: clipId) {
                if let video = videoURL(summary) { player = AVPlayer(url: video) }
                #if DEBUG
                // Test hook: -SCShare YES opens the Share screen of the clip.
                if UserDefaults.standard.bool(forKey: "SCShare") { sharesClip = true }
                #endif
            }
            .sheet(isPresented: $sharesClip) {
                if let database {
                    NavigationStack {
                        ShareScreen(clipId: clipId, database: database, posting: model.posting)
                    }
                }
            }
            .onDisappear { player?.pause() }
        } else {
            ContentUnavailableView("The clip is gone", systemImage: "film")
        }
    }

    private func videoURL(_ summary: ClipSummary) -> URL? {
        summary.render(.video).map { AppInfo.fileURL(forLibraryPath: $0.path) }
    }
}
