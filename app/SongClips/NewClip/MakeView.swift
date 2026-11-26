import SwiftUI

/// Screen 3: choose the look of the video, then make it. Make adds a render job to the queue of
/// the app and goes back at once (issue #69). The toolbar and the Library show the progress.
struct MakeView: View {
    @State private var model: MakeModel
    /// The artwork for the preview, from iTunes. The video uses the cover that the engine finds.
    @State private var previewArt: NSImage?
    /// The image file of the user in the style, read one time for each file.
    @State private var ownImage: (path: String, image: NSImage?)?
    @Environment(\.renderQueue) private var queue
    /// Called when the clip is in the render queue. The screen then goes away.
    var onQueued: (RenderJob) -> Void
    /// True when the Library makes a clip again.
    var isRemake = false

    init(draft: ClipDraft, database: AppDatabase, style: ClipStyle? = nil, isRemake: Bool = false,
         onQueued: @escaping (RenderJob) -> Void = { _ in }) {
        _model = State(initialValue: MakeModel(draft: draft, database: database, style: style))
        self.isRemake = isRemake
        self.onQueued = onQueued
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(20)
            Divider()
            choosing
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .navigationTitle(isRemake ? "Make again" : "Make the clip")
        .registersUndo(in: [model])
        .focusedSceneValue(\.styleScreen, queue == nil ? nil : StyleScreenActions(make: make))
        #if DEBUG
        .task {
            // Test hook: -SCAutoMake YES starts the clip when the screen opens.
            if UserDefaults.standard.bool(forKey: "SCAutoMake") { make() }
        }
        #endif
    }

    private func make() {
        guard let queue else { return }
        onQueued(model.make(in: queue))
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
        StyleView(style: $model.style,
                  content: ClipContent(art: previewArt, artist: model.draft.artist, title: model.draft.title,
                                       ownImage: ownImage?.path == model.style.ownImage?.path ? ownImage?.image : nil,
                                       lyrics: model.lyricLines),
                  seconds: model.draft.lengthSeconds, templates: model.templates)
            .task(id: model.song?.artworkURL) {
                guard let url = model.song?.artworkURL.flatMap(URL.init(string:)),
                      let (data, _) = try? await URLSession.shared.data(from: url) else { return }
                previewArt = NSImage(data: data)
            }
            .task(id: model.style.ownImage?.path) {
                guard let own = model.style.ownImage else { ownImage = nil; return }
                ownImage = (own.path, own.load())
            }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Text("The clip renders in the background. You can start the next clip at once.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                make()
            } label: {
                Label("Make the clip", systemImage: "film")
            }
            .buttonStyle(.borderedProminent)
            .tint(.brand)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(queue == nil)
        }
    }
}
