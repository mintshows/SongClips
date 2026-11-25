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
/// A site with a login in Settings gets the clip directly (#14). The other sites open in a
/// browser with the text.
struct ShareView: View {
    @State private var model: ShareModel
    @Environment(\.openBrowserTab) private var openBrowserTab
    @AppStorage(BlueskyLogin.handleKey) private var blueskyHandle = ""
    @AppStorage(MastodonLogin.accountKey) private var mastodonAccount = ""
    @State private var confirmsPost = false

    init(clipId: Int64, database: AppDatabase, accounts: (any PostingAccounts)? = nil) {
        _model = State(initialValue: ShareModel(clipId: clipId, database: database, accounts: accounts))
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
        .onChange(of: blueskyHandle) { model.refreshAccounts() }
        .onChange(of: mastodonAccount) { model.refreshAccounts() }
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
                    Text(linksNote)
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

    private var linksNote: String {
        let direct = SocialSite.allCases.filter(model.postsDirectly)
        guard !direct.isEmpty else { return "To change the links, edit the links post in the Library." }
        let names = ListFormatter.localizedString(byJoining: direct.map(\.name))
        return "\(names) \(direct.count == 1 ? "gets" : "get") the links in a reply, with the cover. To change the links, edit the links post in the Library."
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
                    .foregroundStyle(model.sitesToPost.contains(where: model.isTooLong(on:)) ? .orange : .secondary)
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
                if model.directSites.isEmpty {
                    model.openSelected(inApp: openBrowserTab)
                } else {
                    confirmsPost = true
                }
            } label: {
                Label(mainTitle, systemImage: model.directSites.isEmpty ? "safari" : "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.sitesToPost.isEmpty || model.isPosting || model.directSites.contains(where: model.isTooLong(on:)))
            .keyboardShortcut(.return, modifiers: .command)
            .confirmationDialog(confirmTitle, isPresented: $confirmsPost) {
                Button("Post") {
                    model.openSelected(inApp: openBrowserTab)
                    Task { await model.postSelected() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(confirmMessage)
            }
        }
    }

    private var mainTitle: String {
        let direct = model.directSites, browser = model.browserSites
        let all = model.sitesToPost
        if direct.isEmpty { return browser.count == 1 ? "Open \(browser[0].name)" : "Open \(browser.count) Sites" }
        if browser.isEmpty { return direct.count == 1 ? "Post to \(direct[0].name)" : "Post to \(direct.count) Sites" }
        return "Post and Open \(all.count) Sites"
    }

    private var confirmTitle: String {
        "Post to " + ListFormatter.localizedString(byJoining: model.directSites.map(\.name)) + " now?"
    }

    private var confirmMessage: String {
        let accounts = model.directSites.compactMap { model.accountNames[$0] }
        let what = model.directSites.contains { model.replyText(on: $0) != nil }
            ? "The clip and a reply with the links go out as public posts"
            : "The clip goes out as a public post"
        return "\(what) from \(ListFormatter.localizedString(byJoining: accounts)). You can delete them later on this screen."
    }
}

/// One site: the checkbox, the character count, the post status and the actions.
private struct SiteRow: View {
    var site: SocialSite
    @Bindable var model: ShareModel
    @Environment(\.openBrowserTab) private var openBrowserTab
    @Environment(\.openSettings) private var openSettings
    @State private var confirmsDelete = false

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
            if site.supportsDirectPosting && !model.postsDirectly(site) {
                Button("Log In…") { openSettings() }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help("Log in to \(site.name) in Settings, so the app posts the clip directly")
            }
            Spacer(minLength: 8)
            if site.showsCount { count }
            status
            actions
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .confirmationDialog("Delete the \(site.name) post?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { Task { await model.deletePosts(on: site) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the clip post and its reply on \(site.name). The clip stays in the library.")
        }
    }

    private var how: String {
        if let account = model.accountNames[site] {
            return model.replyText(on: site) == nil
                ? "Posts the clip as \(account)"
                : "Posts as \(account): the clip, then a reply with the links"
        }
        let place = site.usesBuiltInBrowser && openBrowserTab != nil ? "Post in Browser" : "your browser"
        return site.fillsInText ? "Opens in \(place) with the text filled in" : "Opens in \(place). Paste the text."
    }

    /// The length of the first post and, for a direct post, of the reply.
    private var count: some View {
        let count = model.count(on: site)
        let reply = model.replyCount(on: site)
        let tooLong = count > site.limit || (reply ?? 0) > site.limit
        let text = "\(count) / \(site.limit)" + (reply.map { " · reply \($0)" } ?? "")
        var help = tooLong ? "The text is too long for \(site.name)." : "Characters, as \(site.name) counts them."
        if let reply { help += " The caption has \(count). The reply with the links has \(reply)." }
        return Text(text)
            .font(.caption.monospacedDigit())
            .foregroundStyle(tooLong ? .orange : .secondary)
            .help(help)
    }

    @ViewBuilder private var status: some View {
        let parts = model.summary?.posts(on: site) ?? []
        if let step = model.working[site] {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(step).font(.callout).foregroundStyle(.secondary)
            }
        } else if let reply = parts.first(where: { $0.part == 2 }), reply.status == .failed,
                  parts.first?.status == .posted {
            Label("Reply failed", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help((reply.error ?? "The reply failed.") + " Post Now sends the reply only.")
        } else if let post = model.post(on: site) {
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
            if model.postsDirectly(site) && model.needsPost(on: site) {
                Button("Post to \(site.name) Now") { Task { await model.post(on: site) } }
                    .disabled(model.working[site] != nil || model.isTooLong(on: site))
            }
            Button(model.postsDirectly(site) ? "Open \(site.name) in Browser" : "Open \(site.name)") {
                model.open(site, inApp: openBrowserTab)
            }
            if post == nil || post?.status == .failed || post?.status == .pending {
                Button("Mark as Posted") { model.markPosted(site) }
            }
            if post?.status == .marked {
                Button("Mark as Not Posted") { model.unmarkPosted(site) }
            }
            if model.canDelete(on: site) {
                Divider()
                Button("Delete Post…", role: .destructive) { confirmsDelete = true }
                    .disabled(model.working[site] != nil)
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
