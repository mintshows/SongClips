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
    /// The links box shows the exact links post, not the summary (#151).
    @State private var showsFullLinksText = false
    /// Closes the screen. Nil shows no Done button.
    private let onDone: (() -> Void)?

    /// `posting` is the center of the app, so the Library shows the posts that go out from here.
    init(clipId: Int64, database: AppDatabase, posting: PostingCenter? = nil, onDone: (() -> Void)? = nil) {
        _model = State(initialValue: ShareModel(clipId: clipId, database: database, posting: posting))
        self.onDone = onDone
    }

    var body: some View {
        VStack(spacing: 0) {
            if let summary = model.summary {
                HStack(alignment: .top, spacing: 28) {
                    ShareClipColumn(summary: summary)
                        .frame(width: 230)
                        .padding([.leading, .vertical], 20)
                    // The caption, the links and the sites scroll as one column. The site list has
                    // no height of its own, so all its rows show. The scroll view runs from the top
                    // to the footer and to the right edge, so its edge and its scroller show that
                    // the column scrolls. The footer with the buttons stays in place.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            caption
                            links
                            sites
                        }
                        .frame(maxWidth: 680, alignment: .leading)
                        .padding(.vertical, 20)
                        .padding(.trailing, 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    // A fade above the footer while more sites follow below.
                    .bottomScrollCue()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Divider()
                footer
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            } else {
                ContentUnavailableView("The clip is not in the library", systemImage: "film",
                                       description: Text("It was deleted."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let onDone {
                    Divider()
                    HStack {
                        Spacer()
                        Button("Done", action: onDone)
                            .controlSize(.large)
                            .keyboardShortcut(.cancelAction)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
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
                        .foregroundStyle(Color(nsColor: .placeholderTextColor))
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
                    .tint(on ? .accentColor : nil)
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
                    Group {
                        if showsFullLinksText {
                            Text(linksPost)
                                .textSelection(.enabled)
                        } else {
                            Text(Self.linksSummaryText(linksPost))
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .tint(Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    Button(showsFullLinksText ? "Hide Full Text" : "Show Full Text") {
                        showsFullLinksText.toggle()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help(showsFullLinksText ? "Show the services only" : "Show the links post as it goes out")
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

    /// The text lines of the links post, and the links as one line of service names. A click on a
    /// name opens its link.
    static func linksSummaryText(_ linksPost: String) -> AttributedString {
        let summary = LinksSummary.make(from: linksPost)
        var text = AttributedString()
        for (number, line) in summary.lines.enumerated() {
            if number > 0 { text += AttributedString("\n") }
            switch line {
            case .text(let value):
                text += AttributedString(value)
            case .links:
                for (position, link) in summary.links.enumerated() {
                    if position > 0 { text += AttributedString(LinksSummary.separator) }
                    var name = AttributedString(link.label)
                    if let url = URL(string: link.url) {
                        name.link = url
                        name.underlineStyle = .single
                    }
                    text += name
                }
            }
        }
        return text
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
            // All rows at their natural height: the list never scrolls on its own.
            .fixedSize(horizontal: false, vertical: true)
            // No fill under the rows: on a fill, the border of an unchecked box is faint.
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        }
    }

    // MARK: Footer

    /// One footer for the screen. The main button acts on each checked site that has no post yet.
    private var footer: some View {
        let scope = model.scope
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if scope.tooLong.isEmpty {
                    Text(scope.summary).foregroundStyle(.secondary)
                } else {
                    ErrorText(scope.summary)
                }
                if let message = model.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                if let error = model.errorMessage {
                    ErrorText(error).font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            Button {
                model.copyText()
                model.message = "The text is copied."
            } label: {
                Label("Copy Text", systemImage: "doc.on.doc")
            }
            .controlSize(.large)
            .help("Copy the caption and the links")
            if let onDone {
                Button("Done", action: onDone)
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
            Button {
                if scope.needsConfirmation {
                    confirmsPost = true
                } else {
                    Task { await model.postToCheckedSites(inApp: openBrowserTab) }
                }
            } label: {
                Label(scope.title, systemImage: scope.systemImage)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!scope.canRun || model.isPosting)
            // Return makes a new line in the caption, so the main button uses Command-Return.
            .keyboardShortcut(.return, modifiers: .command)
            .help(scope.summary)
            .confirmationDialog(confirmTitle(scope), isPresented: $confirmsPost) {
                Button("Post") {
                    Task { await model.postToCheckedSites(inApp: openBrowserTab) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(confirmMessage(scope))
            }
        }
    }

    private func confirmTitle(_ scope: PostScope) -> String {
        "Post to \(PostScope.names(scope.direct)) now?"
    }

    private func confirmMessage(_ scope: PostScope) -> String {
        let accounts = scope.direct.compactMap { model.accountNames[$0] }
        let what = scope.withReply
            ? "The clip and a reply with the links go out as public posts"
            : "The clip goes out as a public post"
        var text = "\(what) from \(ListFormatter.localizedString(byJoining: accounts)). You can delete them later on this screen."
        if !scope.browser.isEmpty {
            text += " \(PostScope.names(scope.browser)) \(scope.browser.count == 1 ? "opens" : "open") in a browser."
        }
        return text
    }
}

/// One site: the checkbox, the state of the post, the count, one next step and the menu.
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
                        detail
                    }
                }
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            if site.showsCount && model.isSelected(site) && model.needsPost(on: site) { count }
            nextStep
            menu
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

    /// The line under the site name: the state of the post when there is one, else how the
    /// site gets the clip. Only the symbol has a color. A failed post shows its reason beside
    /// "Failed" in the primary color, because the user acts on it. Other text is secondary.
    @ViewBuilder private var detail: some View {
        if let status = model.summary?.postStatus(on: site) {
            PostStatusLabel(status: status, site: site, primaryTitle: status.needsAttention,
                            reason: PostRecovery.shortReason(for: status, on: site, isLoggedIn: model.postsDirectly(site)))
                .font(.caption)
        } else if model.opened.contains(site) {
            Text("Opened in a browser").font(.caption).foregroundStyle(.secondary)
        } else {
            Text(how).font(.caption).foregroundStyle(.secondary)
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

    /// The step of a post that goes out now, else the one action for the state of the site.
    @ViewBuilder private var nextStep: some View {
        if let step = model.working[site] {
            PostStepLabel(step: step)
        } else {
            switch model.nextStep(on: site) {
            case .logIn:
                Button("Log In…") { openSettings() }
                    .buttonStyle(.link)
                    .font(.callout)
                    .help("Log in to \(site.name) in Settings, so the app posts the clip directly")
            case .markPosted:
                Button("Mark as Posted") { model.markPosted(site) }
                    .buttonStyle(.link)
                    .font(.callout)
                    .help("Record that the post is on \(site.name)")
            case .viewPost(let link):
                Link("View Post", destination: link).font(.callout)
            case nil:
                EmptyView()
            }
        }
    }

    private var menu: some View {
        let post = model.post(on: site)
        return Menu {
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
                .aspectRatio(summary.aspectRatio, contentMode: .fit)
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
