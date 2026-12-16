import PhotosUI
import SwiftUI

/// The look of the clip on the iPhone (#207, #213): the template, the format, the background,
/// your own image, the art, the text and the lyrics, plus the saved templates. It changes
/// `MakeModel.style`, as the Style inspector on the Mac does.
struct LookScreen: View {
    let session: EditorSession

    @State private var choosesPhoto = false
    @State private var photo: PhotosPickerItem?
    /// How the next chosen photo is used.
    @State private var nextUse: OwnImage.Use = .background
    @State private var imageError: String?
    @State private var newTemplateName: String?
    @State private var renaming: SavedTemplate?
    @State private var renameText = ""

    private var look: MakeModel { session.look }
    private var templates: TemplateLibrary { session.look.templates }

    var body: some View {
        @Bindable var look = session.look
        ScrollViewReader { proxy in
        Form {
            Section {
                ClipFramePreview(content: session.content, style: look.style, height: 220)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section("Template") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ClipStyle.Layout.allCases) { layout in
                            PhoneTemplateTile(layout: layout, selected: look.style.layout == layout,
                                              content: session.content, style: look.style) {
                                look.style.layout = layout
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            }
            Section("Video") {
                Picker("Format", selection: $look.style.format) {
                    ForEach(ClipFormat.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
                Picker("Background", selection: background) {
                    ForEach(ClipStyle.Background.allCases) { background in
                        Text(background.label).tag(background)
                    }
                }
                Picker("Art size", selection: $look.style.artSize) {
                    ForEach(ClipStyle.ArtSize.allCases) { size in
                        Text(size.label).tag(size)
                    }
                }
                .disabled(!look.style.layout.usesArtSize)
            }
            ownImageSection
            Section("Text") {
                Picker("Font", selection: $look.style.font) {
                    ForEach(ClipStyle.FontChoice.allCases) { font in
                        Text(font.label).tag(font)
                    }
                }
                Picker("Highlight", selection: $look.style.highlight) {
                    ForEach(ClipStyle.Highlight.allCases) { highlight in
                        Text(highlight.label).tag(highlight)
                    }
                }
                Toggle("Progress bar", isOn: $look.style.progressBar)
            }
            Section {
                LyricStylePicker(style: $look.style, hasLyrics: !session.clipLines.isEmpty)
            } header: {
                Text("Lyrics")
            } footer: {
                Text(session.lyrics.summary)
            }
            myTemplatesSection
            Section {
                Button("Default Look") { look.style = ClipStyle(format: look.style.format) }
                    .disabled(look.style == ClipStyle(format: look.style.format))
            } footer: {
                Text("Colors come from the album art, or from your image when it is the cover art. The next clip starts with this look.")
            }
            .id("end")
        }
        #if DEBUG
        // Test hook: -SCLookBottom YES shows the end of the screen.
        .task {
            guard UserDefaults.standard.bool(forKey: "SCLookBottom") else { return }
            try? await Task.sleep(for: .seconds(1))
            proxy.scrollTo("end", anchor: .bottom)
        }
        #endif
        }
        .navigationTitle("Look")
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $choosesPhoto, selection: $photo, matching: .images)
        #if DEBUG
        // Test hook: -SCLookImage <file> uses that image file as the background.
        .onAppear {
            guard let path = UserDefaults.standard.string(forKey: "SCLookImage"), look.style.ownImage == nil,
                  let image = try? OwnImage.importFile(URL(filePath: path)) else { return }
            look.style.setOwnImage(image)
        }
        #endif
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await usePhoto(item) }
        }
        .alert("The image was not added", isPresented: Binding(get: { imageError != nil }, set: { if !$0 { imageError = nil } })) {
            Button("OK") { imageError = nil }
        } message: {
            Text(imageError ?? "")
        }
        .alert("Save the look as a template", isPresented: Binding(get: { newTemplateName != nil },
                                                                  set: { if !$0 { newTemplateName = nil } })) {
            TextField("Name", text: Binding(get: { newTemplateName ?? "" }, set: { newTemplateName = $0 }))
            Button("Save") {
                if let name = newTemplateName { templates.save(name: name, style: look.style) }
                newTemplateName = nil
            }
            .disabled(newTemplateName?.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
            Button("Cancel", role: .cancel) { newTemplateName = nil }
        } message: {
            if templates.hasTemplate(named: newTemplateName ?? "") {
                Text("A template with this name is saved. Save replaces its look.")
            } else {
                Text("The template keeps all of this look but the format, so you can use it in any size.")
            }
        }
        .alert("Rename the template", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let renaming { templates.rename(renaming, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert("Templates", isPresented: Binding(get: { templates.errorMessage != nil },
                                                 set: { if !$0 { templates.errorMessage = nil } })) {
            Button("OK") { templates.errorMessage = nil }
        } message: {
            Text(templates.errorMessage ?? "")
        }
    }

    // MARK: Your image

    @ViewBuilder private var ownImageSection: some View {
        if let image = look.style.ownImage {
            Section("Your image") {
                HStack(spacing: 12) {
                    Image(uiImage: session.content.ownImage ?? UIImage())
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                    Text(image.name).lineLimit(1)
                    Spacer()
                }
                if session.content.ownImage == nil {
                    ErrorText("The image file is missing. Choose it again.").font(.footnote)
                }
                Picker("Use it as", selection: ownImageUse) {
                    ForEach(OwnImage.Use.allCases) { Text($0.label).tag($0) }
                }
                Button("Choose Another Photo", systemImage: "photo") { choosePhoto(as: image.use) }
                Button("Remove Image", systemImage: "trash", role: .destructive) { look.style.setOwnImage(nil) }
            }
        } else {
            Section {
                Button("Add Your Photo", systemImage: "photo.badge.plus") { choosePhoto(as: .background) }
            } footer: {
                Text("Use a photo as the background, or in place of the album art.")
            }
        }
    }

    /// "Your image" without an image opens the photo picker first.
    private var background: Binding<ClipStyle.Background> {
        Binding {
            look.style.background
        } set: { value in
            if value != .ownImage {
                look.style.background = value
            } else if var image = look.style.ownImage {
                image.use = .background
                look.style.setOwnImage(image)
            } else {
                choosePhoto(as: .background)
            }
        }
    }

    private var ownImageUse: Binding<OwnImage.Use> {
        Binding {
            look.style.ownImage?.use ?? .background
        } set: { use in
            guard var image = look.style.ownImage else { return }
            image.use = use
            look.style.setOwnImage(image)
        }
    }

    private func choosePhoto(as use: OwnImage.Use) {
        nextUse = use
        photo = nil
        choosesPhoto = true
    }

    /// Writes the photo to a temporary file, then copies it into the library as the Mac does.
    private func usePhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw OwnImage.Failed() }
            let file = FileManager.default.temporaryDirectory.appending(path: "Photo-\(UUID().uuidString)")
            try data.write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            var image = try OwnImage.importFile(file, use: nextUse)
            image.name = "Photo"
            look.style.setOwnImage(image)
        } catch {
            imageError = error.localizedDescription
        }
    }

    // MARK: My templates

    private var myTemplatesSection: some View {
        Section {
            ForEach(templates.templates) { template in
                Button {
                    look.style = template.applied(to: look.style)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: template.matches(look.style) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(template.matches(look.style) ? Color.accentColor : Color.secondary)
                        Text(template.name).foregroundStyle(Color.primary).lineLimit(1)
                        if template.isDefault {
                            Text("New clips")
                                .font(.caption2)
                                .foregroundStyle(Color.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(.quaternary))
                        }
                        Spacer()
                    }
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { templates.delete(template) }
                    Button("Rename") {
                        renameText = template.name
                        renaming = template
                    }
                    .tint(.gray)
                }
                .contextMenu {
                    Button(template.isDefault ? "Stop Using for New Clips" : "Use for New Clips") {
                        templates.setDefault(template.isDefault ? nil : template)
                    }
                    Button("Rename…") {
                        renameText = template.name
                        renaming = template
                    }
                    Button("Delete", role: .destructive) { templates.delete(template) }
                }
                .accessibilityAddTraits(template.matches(look.style) ? .isSelected : [])
            }
            Button("Save Current Look…", systemImage: "plus") {
                newTemplateName = templates.templates.first { $0.matches(look.style) }?.name ?? ""
            }
        } header: {
            Text("My templates")
        } footer: {
            Text(templates.templates.isEmpty
                 ? "Save this look to use it again. A template can also be the start for new clips."
                 : "Touch and hold a template to use it for new clips, to rename it or to delete it.")
        }
    }
}

/// A small picture of one template, drawn with the current content and settings.
private struct PhoneTemplateTile: View {
    var layout: ClipStyle.Layout
    var selected: Bool
    var content: ClipContent
    var style: ClipStyle
    var action: () -> Void

    private var tileStyle: ClipStyle {
        var tile = style
        tile.layout = layout
        tile.format = .square
        tile.progressBar = false
        return tile
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ClipFramePreview(content: content, style: tileStyle, height: 96)
                Text(layout.label)
                    .font(.caption)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
            }
            .padding(6)
            .frame(width: 116)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color.accentColor.opacity(0.15) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3),
                                                                     lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(layout.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
