import SwiftUI

/// The look of the clip on the iPhone (#207): format, layout, background, art, font, highlight,
/// progress bar and lyrics. It changes `MakeModel.style`, as the Style inspector on the Mac does.
/// Templates and your own image come in phase 5.
struct LookScreen: View {
    let session: EditorSession

    var body: some View {
        @Bindable var look = session.look
        Form {
            Section {
                ClipFramePreview(content: session.content, style: look.style, height: 220)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section("Video") {
                Picker("Format", selection: $look.style.format) {
                    ForEach(ClipFormat.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
                Picker("Layout", selection: $look.style.layout) {
                    ForEach(ClipStyle.Layout.allCases) { layout in
                        Text(layout.label).tag(layout)
                    }
                }
                Picker("Background", selection: $look.style.background) {
                    // Your own image comes in phase 5.
                    ForEach(ClipStyle.Background.allCases.filter { $0 != .ownImage || look.style.background == .ownImage }) { background in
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
        }
        .navigationTitle("Look")
        .navigationBarTitleDisplayMode(.inline)
    }
}
