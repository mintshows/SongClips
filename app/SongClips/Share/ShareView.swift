import AVKit
import SwiftUI

extension SocialSite {
    /// The site icon in the asset catalog (from Simple Icons, see THIRD_PARTY_NOTICES.md).
    var iconAssetName: String { "site-\(rawValue)" }

    /// The brand color (from Simple Icons). Nil means the primary text color: X and Threads are black.
    var brandColor: Color? {
        switch self {
        case .bluesky: Color(hex: 0x1185FE)
        case .mastodon: Color(hex: 0x6364FF)
        case .facebook: Color(hex: 0x0866FF)
        case .instagram: Color(hex: 0xFF0069)
        case .threads, .x: nil
        }
    }
}

/// The icon of a social site in its brand color.
struct SiteIcon: View {
    var site: SocialSite
    var size: CGFloat = 18

    var body: some View {
        Image(site.iconAssetName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(site.brandColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            .accessibilityHidden(true)
    }
}

/// Screen 4: write the caption, choose the sites, then post. Issue #13.
/// Until direct posting comes (#14, #15), each site opens in the browser with the text.
struct ShareView: View {
    @State private var model: ShareModel
    @Environment(\.openBrowserTab) private var openBrowserTab

    init(clipId: Int64, database: AppDatabase) {
        _model = State(initialValue: ShareModel(clipId: clipId, database: database))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let summary = model.summary {
                HStack(alignment: .top, spacing: 28) {
                    ShareClipColumn(summary: summary)
                        .frame(width: 230)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            caption
                            links
                            sites
                        }
                        .padding(.trailing, 4)
                        .frame(maxWidth: 680, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Divider()
                footer
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            } else {
                ContentUnavailableView("The clip is not in the library", systemImage: "film",
                                       description: Text("It was deleted."))
            }
        }
        .navigationTitle("Post to Sites")
        .task { await model.observe() }
        .task(id: model.draft) {
            // Save after a short pause in typing.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            model.saveDraft()
        }
        .onDisappear { model.saveDraft() }
    }

    // MARK: Caption

    private var caption: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Caption").font(.headline)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.draft.caption)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .accessibilityLabel("Caption")
                if model.draft.caption.isEmpty {
                    Text("Say something about the song")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 80, maxHeight: 140)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))

            HStack(spacing: 6) {
                Text("Hashtags:").font(.callout).foregroundStyle(.secondary)
                ForEach(model.hashtags, id: \.self) { tag in
                    let on = Hashtags.contains(tag, in: model.draft.caption)
                    Button {
                        model.toggleHashtag(tag)
                    } label: {
                        Label(tag, systemImage: on ? "checkmark" : "plus")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(on ? .orange : nil)
                    .help(on ? "Remove \(tag) from the caption" : "Add \(tag) to the caption")
                }
            }
        }
    }

    // MARK: Links

    private var links: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Add the streaming links after the caption", isOn: $model.draft.addLinks)
                .disabled(model.linksPost == nil)
            if let linksPost = model.linksPost {
                if model.draft.addLinks {
                    Text(linksPost)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    Text("To change the links, edit the links post in the Library.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("This clip has no links post.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Sites

    private var sites: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Post to").font(.headline)
            VStack(spacing: 0) {
                ForEach(SocialSite.allCases) { site in
                    SiteRow(site: site, model: model)
                    if site != SocialSite.allCases.last { Divider() }
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.plan)
                    .foregroundStyle(model.sitesToOpen.contains(where: model.isTooLong(on:)) ? .orange : .secondary)
                if let message = model.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                if let error = model.errorMessage {
                    Text(error).font(.callout).foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                model.copyText()
                model.message = "The text is copied."
            } label: {
                Label("Copy Text", systemImage: "doc.on.doc")
            }
            .controlSize(.large)
            Button {
                model.openSelected(inApp: openBrowserTab)
            } label: {
                let sites = model.sitesToOpen
                Label(sites.count == 1 ? "Open \(sites[0].name)" : "Open \(sites.count) Sites", systemImage: "safari")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.sitesToOpen.isEmpty)
            .keyboardShortcut(.return, modifiers: .command)
        }
    }
}

/// One site: the checkbox, the character count, the post status and the actions.
private struct SiteRow: View {
    var site: SocialSite
    @Bindable var model: ShareModel
    @Environment(\.openBrowserTab) private var openBrowserTab

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: Binding(get: { model.isSelected(site) }, set: { model.setSelected(site, $0) })) {
                HStack(spacing: 8) {
                    SiteIcon(site: site)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(site.name).font(.body.weight(.semibold))
                        Text(how).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            if site.showsCount {
                let count = model.count(on: site)
                Text("\(count) / \(site.limit)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(count > site.limit ? .orange : .secondary)
                    .help(count > site.limit ? "The text is too long for \(site.name)." : "Characters, as \(site.name) counts them")
            }
            status
            actions
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var how: String {
        let place = site.usesBuiltInBrowser && openBrowserTab != nil ? "Post in Browser" : "your browser"
        return site.fillsInText ? "Opens in \(place) with the text filled in" : "Opens in \(place). Paste the text."
    }

    @ViewBuilder private var status: some View {
        if let post = model.post(on: site) {
            switch post.status {
            case .posted, .marked:
                Label("Posted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .help(post.postedAt.map { "Posted \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Posted")
            case .pending:
                Label("Not finished", systemImage: "clock").foregroundStyle(.secondary)
            case .failed:
                Label("Failed", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(post.error ?? "The post failed.")
            }
        } else if model.opened.contains(site) {
            Text("Opened").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actions: some View {
        let post = model.post(on: site)
        if let link = post?.url.flatMap(URL.init(string:)) {
            Link("View Post", destination: link).font(.callout)
        }
        Menu {
            Button("Open \(site.name)") { model.open(site, inApp: openBrowserTab) }
            if post == nil || post?.status == .failed || post?.status == .pending {
                Button("Mark as Posted") { model.markPosted(site) }
            }
            if post?.status == .marked {
                Button("Mark as Not Posted") { model.unmarkPosted(site) }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More for \(site.name)")
        .accessibilityLabel("More for \(site.name)")
    }
}

/// The clip on the left: the video, its details, and a handle to drag the video into a post.
private struct ShareClipColumn: View {
    var summary: ClipSummary
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlayerView(player: player)
                .aspectRatio(summary.format == ClipFormat.square.rawValue ? 1 : 9.0 / 16.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.song.title).font(.headline)
                Text(summary.song.artist).foregroundStyle(.secondary)
            }
            if let url = ClipSharing.videoURL(of: summary) {
                Label("Drag the video into a post", systemImage: "film")
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                    .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                    .help("Drag this into the post in your browser to attach the video")
                Button {
                    ClipSharing.showInFinder(url)
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                .buttonStyle(.link)
            }
        }
        .onAppear {
            if player == nil, let url = ClipSharing.videoURL(of: summary) { player = AVPlayer(url: url) }
        }
        .onDisappear { player?.pause() }
    }
}
