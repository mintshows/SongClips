import SwiftUI

extension ClipSummary {
    /// The stored links, or for older clips the links read from the links post.
    var clipLinks: ClipLinks {
        ClipLinks(json: clip.links) ?? ClipLinks(parsing: clip.caption ?? "")
    }
}

/// The links post with a checkbox for each service. A checkbox adds or removes the line of its
/// service; the text stays editable. Changes are saved to the library and the links text file.
struct LinksPostEditor: View {
    var summary: ClipSummary

    @Environment(\.appDatabase) private var database
    @State private var text: String
    @State private var copied = false
    @State private var saveError: String?
    @State private var isFinding = false
    @State private var findMessage: String?
    private let links: ClipLinks

    init(summary: ClipSummary) {
        self.summary = summary
        links = summary.clipLinks
        _text = State(initialValue: summary.clip.caption ?? "")
    }

    private let columns = [GridItem(.adaptive(minimum: 125), alignment: .leading)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(LinkService.allCases) { service in
                    let available = links.url(for: service) != nil
                    Toggle(isOn: binding(for: service)) {
                        HStack(spacing: 5) {
                            ServiceIcon(service: service, isAvailable: available)
                            Text(service.label)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .disabled(!available)
                    .help(help(for: service))
                }
            }
            TextEditor(text: $text)
                .font(.callout)
                .frame(minHeight: 130)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                .accessibilityLabel("Links post")
            HStack {
                Button {
                    copy(text)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy the links post", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                Button {
                    Task { await findLinks() }
                } label: {
                    Label(isFinding ? "Finding Links…" : "Find Links Again", systemImage: "arrow.clockwise")
                }
                .disabled(isFinding)
                .help("Look for the streaming links of the song again. The text of the post does not change.")
                if isFinding { ProgressView().controlSize(.small) }
                if let saveError {
                    Text(saveError).font(.caption).foregroundStyle(.orange)
                }
            }
            if let findMessage {
                Text(findMessage).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
        .task(id: text) {
            // Save after a short pause in typing.
            guard text != (summary.clip.caption ?? "") else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    private func help(for service: LinkService) -> String {
        guard let url = links.url(for: service) else { return "No link was found for \(service.label)." }
        return service == .songlink ? "One page with the links to every service: \(url)" : url
    }

    private func binding(for service: LinkService) -> Binding<Bool> {
        Binding(
            get: { LinksPost.contains(text, service: service, links: links) },
            set: { on in
                text = LinksPost.set(service, on: on, in: text, links: links)
                LinksPostDefaults.set(service, on: on)
            })
    }

    /// Finds the links again and keeps them with the clip. A service that the new search does
    /// not find keeps its old link. The checkboxes then show the new services.
    private func findLinks() async {
        guard let id = summary.clip.id, let database else { return }
        isFinding = true
        findMessage = nil
        defer { isFinding = false }
        do {
            let found = try await SongLinkFinder.app().find(SongLinkQuery(song: summary.song, source: summary.source)).clipLinks
            let merged = ClipLinks(urls: links.urls.merging(found.urls) { _, new in new })
            try database.updateLinks(clipId: id, links: merged)
            let added = LinkService.allCases.filter { merged.urls[$0] != nil && links.urls[$0] == nil }
            findMessage = added.isEmpty
                ? "No new services were found."
                : "Found: " + ListFormatter.localizedString(byJoining: added.map(\.label)) + ". Check a service to add its line."
        } catch is CancellationError {
        } catch {
            findMessage = "The links were not saved: \(error.localizedDescription)"
        }
    }

    private func save() {
        guard let id = summary.clip.id, let database else { return }
        do {
            try database.updateCaption(clipId: id, caption: text)
            if let file = summary.render(.links) {
                try (text + "\n").write(to: AppInfo.fileURL(forLibraryPath: file.path), atomically: true, encoding: .utf8)
            }
            saveError = nil
        } catch {
            saveError = "Not saved: \(error.localizedDescription)"
        }
    }
}
