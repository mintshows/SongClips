import AVKit
import SwiftUI

/// Screen 3: make the video, then watch it.
struct MakeView: View {
    @State private var model: MakeModel
    /// Goes back to Find for the next clip.
    var onNewClip: () -> Void

    init(draft: ClipDraft, database: AppDatabase, onNewClip: @escaping () -> Void) {
        _model = State(initialValue: MakeModel(draft: draft, database: database))
        self.onNewClip = onNewClip
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(20)
            Divider()
            Group {
                switch model.phase {
                case .choosing:
                    choosing
                case .making:
                    making
                case .done(let summary):
                    DoneView(summary: summary, photosMessage: model.photosMessage,
                             isSavingToPhotos: model.isSavingToPhotos) {
                        Task { await model.saveToPhotos(summary) }
                    }
                case .failed(let message):
                    ContentUnavailableView {
                        Label("The clip was not made", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message).textSelection(.enabled)
                    } actions: {
                        Button("Try again") { model.tryAgain() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .navigationTitle("Make the clip")
        .onDisappear { model.cancel() }
        #if DEBUG
        .task {
            // Test hook: -SCAutoMake YES starts the clip when the screen opens.
            if UserDefaults.standard.bool(forKey: "SCAutoMake"), model.phase == .choosing { model.make() }
        }
        #endif
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            AsyncImage(url: model.song?.artworkURL.flatMap(URL.init(string:))) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(model.draft.title).font(.title3.bold())
                Text(model.draft.artist).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("Clip").font(.caption).foregroundStyle(.secondary)
                Text(clipDescription).font(.callout)
            }
        }
    }

    private var clipDescription: String {
        let draft = model.draft
        var text = "\(formatTenths(draft.startSeconds)) to \(formatTenths(draft.startSeconds + draft.lengthSeconds))"
        if draft.fadeIn > 0 || draft.fadeOut > 0 { text += " · with fades" }
        return text
    }

    // MARK: Phases

    private var choosing: some View {
        Form {
            Picker("Format", selection: $model.format) {
                ForEach(ClipFormat.allCases) { format in
                    Text(format.label).tag(format)
                }
            }
            .pickerStyle(.radioGroup)
            Text("The video shows the album art with the song title and artist. Styles and lyrics come later.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(maxWidth: 460)
    }

    private var making: some View {
        VStack(alignment: .leading, spacing: 16) {
            ProgressView(value: model.step?.fraction ?? 0)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(MakeStep.allCases.filter { $0 != .done }, id: \.self) { step in
                    StepRow(step: step, current: model.step)
                }
            }
            Text(model.lastMessage.isEmpty ? "Starting the engine…" : model.lastMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .frame(width: 380)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            switch model.phase {
            case .choosing, .failed:
                Spacer()
                Button {
                    model.make()
                } label: {
                    Label("Make the clip", systemImage: "film")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.isMaking)
            case .making:
                Spacer()
                Button("Cancel", role: .cancel) { model.cancel() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            case .done(let summary):
                if let video = summary.render(.video) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([AppInfo.fileURL(forLibraryPath: video.path)])
                    } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    .controlSize(.large)
                }
                Spacer()
                Button {
                    onNewClip()
                } label: {
                    Label("Make another clip", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut("n", modifiers: .command)
            }
        }
    }
}

/// One engine step with its state: waiting, running or complete.
private struct StepRow: View {
    var step: MakeStep
    var current: MakeStep?

    private var order: Int { MakeStep.allCases.firstIndex(of: step)! }
    private var currentOrder: Int { current.flatMap { MakeStep.allCases.firstIndex(of: $0) } ?? -1 }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: step.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(order == currentOrder ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .symbolEffect(.pulse, isActive: order == currentOrder)
                .frame(width: 22)
            Text(step.label)
                .foregroundStyle(order > currentOrder ? .secondary : .primary)
            Spacer()
            Group {
                if order < currentOrder {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if order == currentOrder {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 18)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(order < currentOrder ? "Complete" : order == currentOrder ? "Running" : "Waiting")
    }
}

/// The finished clip: the video player and the links text.
private struct DoneView: View {
    var summary: ClipSummary
    var photosMessage: String?
    var isSavingToPhotos: Bool
    var onSaveToPhotos: () -> Void
    @State private var player: AVPlayer?

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            PlayerView(player: player)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 12) {
                Label("Saved in the library", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                if let video = summary.render(.video) {
                    Text(details(video))
                        .foregroundStyle(.secondary)
                }
                if isSavingToPhotos {
                    Label("Adding to Photos…", systemImage: "photo.on.rectangle.angled")
                        .foregroundStyle(.secondary)
                } else if let photosMessage {
                    Label(photosMessage, systemImage: "photo.on.rectangle.angled")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(action: onSaveToPhotos) {
                        Label("Save to Photos", systemImage: "photo.on.rectangle.angled")
                    }
                }
                if let caption = summary.clip.caption, !caption.isEmpty {
                    GroupBox("Links post") {
                        ScrollView {
                            Text(caption)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 220)
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(caption, forType: .string)
                    } label: {
                        Label("Copy the links post", systemImage: "doc.on.doc")
                    }
                } else {
                    Text("The streaming links were not found for this song.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(width: 300)
        }
        .padding(20)
        .onAppear {
            if player == nil, let video = summary.render(.video) {
                player = AVPlayer(url: AppInfo.fileURL(forLibraryPath: video.path))
            }
        }
        .onDisappear { player?.pause() }
    }

    private var aspectRatio: CGFloat {
        guard let video = summary.render(.video), let w = video.width, let h = video.height, h > 0 else { return 9 / 16 }
        return CGFloat(w) / CGFloat(h)
    }

    private func details(_ video: Render) -> String {
        var parts = [String]()
        if let format = video.format { parts.append(format) }
        parts.append("\(Int(summary.clip.lengthSeconds.rounded())) s")
        if let bytes = video.bytes {
            parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
        }
        return parts.joined(separator: " · ")
    }
}
