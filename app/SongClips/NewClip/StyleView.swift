import SwiftUI
import UniformTypeIdentifiers

/// The Style screen (issue #20): a large preview and the controls for the look of the video.
/// It is the first phase of the Make screen.
struct StyleView: View {
    @Binding var style: ClipStyle
    var content: ClipContent
    /// The length of the clip, for the progress bar of the preview.
    var seconds: Double
    /// The saved templates. Nil hides them.
    var templates: TemplateLibrary?
    /// False in the inspector of the editor window (issue #70): the window shows the preview.
    var showsPreview = true
    /// False in the Look tab of the editor window: the Lyrics tab has the lyric style.
    var showsLyricStyle = true

    @State private var playing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choosingImage = false
    /// The use of the next image file that the user chooses.
    @State private var nextUse: OwnImage.Use = .background
    @State private var imageError: String?
    /// The name in the Save alert. Nil when the alert is closed.
    @State private var newTemplateName: String?
    @State private var renaming: SavedTemplate?
    @State private var renameText = ""
    /// The visible height of the controls in the inspector. A small height shows the templates in one row.
    @State private var controlsHeight: CGFloat = .infinity

    /// Below this inspector height, the templates are one row of small tiles, so Format and
    /// Background still show at the minimum size of the editor window (900 × 600).
    static let compactHeight: CGFloat = 720

    /// The number of template columns for the visible height of the controls: 4 small tiles in
    /// one row when the height is small, else 2 columns of large tiles.
    static func templateColumns(forHeight height: CGFloat) -> Int {
        height < compactHeight ? 4 : 2
    }

    var body: some View {
        Group {
            if showsPreview {
                HStack(alignment: .top, spacing: 24) {
                    previewColumn
                        .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        controls
                            .padding(.trailing, 4)
                    }
                    .frame(width: 400)
                    .scrollIndicators(.automatic)
                    .bottomScrollCue()
                }
                .padding(20)
            } else {
                ScrollView {
                    controls
                        .padding(16)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
                .bottomScrollCue()
            }
        }
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): useImage(url, as: nextUse)
            case .failure(let error): imageError = error.localizedDescription
            }
        }
        .alert("Save the look as a template", isPresented: Binding(get: { newTemplateName != nil },
                                                                  set: { if !$0 { newTemplateName = nil } })) {
            TextField("Name", text: Binding(get: { newTemplateName ?? "" }, set: { newTemplateName = $0 }))
            Button("Save") {
                if let name = newTemplateName { templates?.save(name: name, style: style) }
                newTemplateName = nil
            }
            .disabled(newTemplateName?.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
            Button("Cancel", role: .cancel) { newTemplateName = nil }
        } message: {
            if templates?.hasTemplate(named: newTemplateName ?? "") == true {
                Text("A template with this name is saved. Save replaces its look.")
            } else {
                Text("The template keeps all of this look but the format, so you can use it in any size.")
            }
        }
        .alert("Rename the template", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let renaming { templates?.rename(renaming, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert("Templates", isPresented: Binding(get: { templates?.errorMessage != nil },
                                                 set: { if !$0 { templates?.errorMessage = nil } })) {
            Button("OK") { templates?.errorMessage = nil }
        } message: {
            Text(templates?.errorMessage ?? "")
        }
        .alert("The image was not added", isPresented: Binding(get: { imageError != nil }, set: { if !$0 { imageError = nil } })) {
            Button("OK") { imageError = nil }
        } message: {
            Text(imageError ?? "")
        }
    }

    /// Copies the image file into the library and puts it in the style.
    private func useImage(_ url: URL, as use: OwnImage.Use) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            style.setOwnImage(try OwnImage.importFile(url, use: use))
        } catch {
            imageError = error.localizedDescription
        }
    }

    private func chooseImage(as use: OwnImage.Use) {
        nextUse = use
        choosingImage = true
    }

    /// "Your image" without an image opens the file panel first.
    private var background: Binding<ClipStyle.Background> {
        Binding {
            style.background
        } set: { value in
            if value != .ownImage {
                style.background = value
            } else if var image = style.ownImage {
                image.use = .background
                style.setOwnImage(image)
            } else {
                chooseImage(as: .background)
            }
        }
    }

    private var ownImageUse: Binding<OwnImage.Use> {
        Binding {
            style.ownImage?.use ?? .background
        } set: { use in
            guard var image = style.ownImage else { return }
            image.use = use
            style.setOwnImage(image)
        }
    }

    // MARK: Preview

    private var previewColumn: some View {
        VStack(spacing: 12) {
            GeometryReader { box in
                let height = min(box.size.height, box.size.width / style.format.aspectRatio)
                ClipFramePreview(content: content, style: style, height: max(height, 80), playing: playing, seconds: seconds)
                    .frame(width: box.size.width, height: box.size.height)
                    .animation(reduceMotion ? nil : .default, value: style)
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                useImage(url, as: style.ownImage?.use ?? .background)
                return true
            }
            .help("Drop an image file here to use it in the video.")
            HStack(spacing: 10) {
                Button {
                    playing.toggle()
                } label: {
                    Label(playing ? "Stop" : "Play Preview", systemImage: playing ? "stop.fill" : "play.fill")
                        .frame(minWidth: 110)
                }
                .help("Show the record, the lyrics and the progress bar as they move in the video. There is no sound.")
                Text(style.format.label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("Template") {
                let columns = Self.templateColumns(forHeight: controlsHeight)
                let compact = columns > 2
                let spacing: CGFloat = compact ? 6 : 10
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
                    ForEach(ClipStyle.Layout.allCases) { layout in
                        TemplateTile(layout: layout, selected: style.layout == layout, content: content, style: style,
                                     compact: compact) {
                            style.layout = layout
                        }
                    }
                }
            }

            section("Format") {
                VStack(spacing: 6) {
                    ForEach(ClipFormat.allCases) { format in
                        FormatRow(format: format, selected: style.format == format) { style.format = format }
                    }
                }
            }

            section("Background") {
                Picker("Background", selection: background) {
                    ForEach(ClipStyle.Background.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // The section shows only when the clip has an image of the user. The Background
            // choice "Your image" opens the file panel, and a drop on the preview also works.
            if let image = style.ownImage {
                section("Your image") {
                    HStack(spacing: 10) {
                        Image(nsImage: content.ownImage ?? NSImage())
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 40, height: 40)
                            .background(.quaternary)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .accessibilityHidden(true)
                        Text(image.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Change…") { chooseImage(as: image.use) }
                        Button("Remove") { style.setOwnImage(nil) }
                    }
                    Picker("Use it as", selection: ownImageUse) {
                        ForEach(OwnImage.Use.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    if content.ownImage == nil {
                        Label("The image file is missing. The video uses the album art.", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            section("Art size") {
                Picker("Art size", selection: $style.artSize) {
                    ForEach(ClipStyle.ArtSize.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(!style.layout.usesArtSize)
                if !style.layout.usesArtSize {
                    Text("\(style.layout.label) does not use this setting.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            section("Font") {
                Picker("Font", selection: $style.font) {
                    ForEach(ClipStyle.FontChoice.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            section("Highlight") {
                HStack(spacing: 10) {
                    ForEach(ClipStyle.Highlight.allCases) { highlight in
                        Swatch(color: highlight.color(in: content.palette(for: style)), label: highlight.label,
                               selected: style.highlight == highlight) { style.highlight = highlight }
                    }
                }
                Toggle("Progress bar at the bottom", isOn: $style.progressBar)
                Text("The progress bar and the lyrics use this color.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if showsLyricStyle {
                section("Lyrics") {
                    LyricStylePicker(style: $style, hasLyrics: !content.lyrics.isEmpty)
                }
            }

            if let templates {
                section("My templates") {
                    myTemplates(templates)
                }
            }

            HStack {
                Text("Colors come from the album art, or from your image when it is the cover art. The next clip starts with this look.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Default Look") { style = ClipStyle(format: style.format) }
                    .disabled(style == ClipStyle(format: style.format))
                    .help("The look of the first version: blurred cover, medium art, sans font, no progress bar.")
            }
        }
    }

    @ViewBuilder
    private func myTemplates(_ library: TemplateLibrary) -> some View {
        if library.templates.isEmpty {
            Text("Save this look to use it again. A template can also be the start for new clips.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(library.templates) { template in
            TemplateRow(template: template, selected: template.matches(style)) {
                style = template.applied(to: style)
            } onRename: {
                renameText = template.name
                renaming = template
            } onDefault: {
                library.setDefault(template.isDefault ? nil : template)
            } onDelete: {
                library.delete(template)
            }
        }
        Button {
            newTemplateName = library.templates.first { $0.matches(style) }?.name ?? ""
        } label: {
            Label("Save Current…", systemImage: "plus")
        }
        .help("Save this look as a template")
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}

/// The lyric styles as buttons, with a note on the lyrics of this part of the song.
struct LyricStylePicker: View {
    @Binding var style: ClipStyle
    /// True when this part of the song has synced lyrics.
    var hasLyrics: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(ClipStyle.LyricStyle.allCases) { choice in
                    LyricStyleChip(choice: choice, selected: style.lyrics == choice) { style.lyrics = choice }
                }
            }
            if style.lyrics != .none && !hasLyrics {
                Label("This part of the song has no synced lyrics, so the clip renders without them. Add them in the Lyrics tab.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if style.lyrics != .none {
                Text("Word times are estimates from the line times.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// One lyric style, as a button with a small sample.
private struct LyricStyleChip: View {
    var choice: ClipStyle.LyricStyle
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.title3)
                    .frame(height: 22)
                Text(choice.label)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lyrics: \(choice.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var symbol: String {
        switch choice {
        case .none: "nosign"
        case .line: "text.alignleft"
        case .karaoke: "music.mic"
        case .typewriter: "character.cursor.ibeam"
        case .wordByWord: "textformat.size.larger"
        case .subtitleBar: "captions.bubble"
        }
    }
}

/// A small picture of one template, drawn with the current content and settings.
private struct TemplateTile: View {
    var layout: ClipStyle.Layout
    var selected: Bool
    var content: ClipContent
    var style: ClipStyle
    /// True for the small tiles in one row, when the inspector is short.
    var compact = false
    var action: () -> Void

    /// The current style with this template, square, without the bar.
    private var tileStyle: ClipStyle {
        var tile = style
        tile.layout = layout
        tile.format = .square
        tile.progressBar = false
        return tile
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: compact ? 4 : 6) {
                ClipFramePreview(content: content, style: tileStyle, height: compact ? 52 : 110)
                // The name is easy to read on each tile. The border and the check mark show the selection.
                Text(layout.label)
                    .font(compact ? .caption : .callout)
                    .multilineTextAlignment(.center)
                    .lineLimit(compact ? 2 : 1, reservesSpace: compact)
            }
            .padding(compact ? 4 : 8)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color.accentColor.opacity(0.15) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3),
                                                                     lineWidth: selected ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(compact ? .callout : .title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .padding(compact ? 2 : 4)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(layout.label)
        .accessibilityLabel(layout.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One video format with its shape and where it works best.
private struct FormatRow: View {
    var format: ClipFormat
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                let side: CGFloat = 22
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary, lineWidth: 1.5)
                    .frame(width: format.aspectRatio >= 1 ? side : side * format.aspectRatio,
                           height: format.aspectRatio >= 1 ? side / format.aspectRatio : side)
                    .frame(width: side, height: side)
                VStack(alignment: .leading, spacing: 1) {
                    Text(format.label).foregroundStyle(.primary)
                    // The hint is secondary, so it does not compete with the format name (R2).
                    Text(format.hint).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            // A light fill and an accent border, so the hint keeps its contrast.
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.07) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor.opacity(0.6) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(format.label), \(format.hint)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A round color button.
private struct Swatch: View {
    var color: RGB
    var label: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Circle()
                    .fill(Color(platformColor: color.platformColor))
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1))
                    .padding(3)
                    .overlay(Circle().strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
                Text(label).font(.caption).foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One saved template: use it, or rename, delete or make it the default for new clips.
private struct TemplateRow: View {
    var template: SavedTemplate
    var selected: Bool
    var onApply: () -> Void
    var onRename: () -> Void
    var onDefault: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onApply) {
                HStack(spacing: 8) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    Text(template.name).lineLimit(1)
                    if template.isDefault {
                        Text("New clips")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(.quaternary))
                            .help("New clips start with this template")
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(template.isDefault ? "\(template.name), the template for new clips" : template.name)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("Use this template. The clip keeps its format.")
            Menu {
                Button(template.isDefault ? "Stop Using for New Clips" : "Use for New Clips", action: onDefault)
                Button("Rename…", action: onRename)
                Divider()
                Button("Delete", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for \(template.name)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.12) : Color.clear))
    }
}
