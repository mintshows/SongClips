import SwiftUI
import UIKit

/// The Post Song Clip screen of the iPhone (#209). It uses the ShareModel of the Mac app.
/// A site with a login in Settings gets the clip directly. For the other sites, the screen copies
/// the text and shows the share sheet with the video. Then you mark each site as posted.
struct ShareScreen: View {
    @State private var model: ShareModel
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openAccountSettings) private var openAccountSettings
    @AppStorage(BlueskyLogin.handleKey) private var blueskyHandle = ""
    @AppStorage(MastodonLogin.accountKey) private var mastodonAccount = ""
    @State private var confirmsPost = false
    @State private var sharesVideo = false

    init(clipId: Int64, database: AppDatabase, posting: PostingCenter) {
        _model = State(initialValue: ShareModel(clipId: clipId, database: database, posting: posting))
    }

    var body: some View {
        ScrollViewReader { proxy in
            form
            #if DEBUG
            // Test hook: -SCShareBottom YES opens the links editor, then shows the end of the screen.
            .task {
                guard UserDefaults.standard.bool(forKey: "SCShareBottom") else { return }
                model.draft.addLinks = true
                try? await Task.sleep(for: .seconds(1))
                proxy.scrollTo("mainButton", anchor: .bottom)
                // -SCShareRun YES then runs the main button. Use it only without logins.
                if UserDefaults.standard.bool(forKey: "SCShareRun"), model.directSites.isEmpty { await run() }
            }
            #endif
        }
    }

    private var form: some View {
        Form {
            if let summary = model.summary {
                caption
                links(summary)
                sites
                Section {
                    mainButton.id("mainButton")
                    Button("Copy Text", systemImage: "doc.on.doc") {
                        model.copyText()
                        model.message = "The text is copied."
                    }
                } footer: {
                    status
                }
            } else {
                ContentUnavailableView("The clip is not in the library", systemImage: "film",
                                       description: Text("It was deleted."))
            }
        }
        .navigationTitle(PostSongClipButton.title)
        .navigationBarTitleDisplayMode(.inline)
        // The screen is a sheet: it closes before the Settings tab shows.
        .environment(\.openAccountSettings) {
            dismiss()
            openAccountSettings()
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .scrollDismissesKeyboard(.interactively)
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
        .confirmationDialog(confirmTitle, isPresented: $confirmsPost, titleVisibility: .visible) {
            Button("Post") { Task { await run() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
        .sheet(isPresented: $sharesVideo) {
            if let video = model.videoURL {
                ActivitySheet(items: [video])
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: Caption

    private var caption: some View {
        Section {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.draft.caption)
                    .frame(minHeight: 120)
                    .accessibilityLabel("Post Your Song Clip")
                if model.draft.caption.isEmpty {
                    Text("Create the post to share your song clip")
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.hashtags, id: \.self) { tag in
                        let on = Hashtags.contains(tag, in: model.draft.caption)
                        Button {
                            model.toggleHashtag(tag)
                        } label: {
                            Label(tag, systemImage: on ? "checkmark" : "plus")
                                .font(.callout)
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? .accentColor : nil)
                    }
                }
            }
        } header: {
            HStack(spacing: 6) {
                SongClipMark().frame(height: 14).foregroundStyle(.tint)
                Text("Post Your Song Clip")
            }
        }
    }

    // MARK: Links

    private func links(_ summary: ClipSummary) -> some View {
        let hasLinks = model.linksPost != nil || !summary.clipLinks.urls.isEmpty
        return Section {
            Toggle("Add the streaming links", isOn: $model.draft.addLinks)
                .disabled(!hasLinks)
            if hasLinks && model.draft.addLinks {
                LinksPostEditor(summary: summary)
                    .id(summary.clip.id)
            }
        } header: {
            Text("Links")
        } footer: {
            if !hasLinks {
                Text("This clip has no links post.")
            } else if model.draft.addLinks {
                Text(linksNote)
            }
        }
    }

    private var linksNote: String {
        let direct = SocialSite.allCases.filter(model.postsDirectly)
        guard !direct.isEmpty else { return "The links go after the caption." }
        let names = ListFormatter.localizedString(byJoining: direct.map(\.name))
        return "\(names) \(direct.count == 1 ? "gets" : "get") the links in a reply, with the cover."
    }

    // MARK: Sites

    private var sites: some View {
        Section("Post to") {
            ForEach(SocialSite.allCases) { site in
                PhoneSiteRow(site: site, model: model) {
                    if let url = model.open(site) { openURL(url) }
                }
            }
        }
    }

    // MARK: Main button

    /// The direct sites post after a confirmation. The other sites get the video from the share sheet.
    private var mainButton: some View {
        let scope = model.scope
        return Button {
            if scope.needsConfirmation {
                confirmsPost = true
            } else {
                Task { await run() }
            }
        } label: {
            HStack {
                if model.isPosting { ProgressView() }
                Label(title(scope), systemImage: scope.direct.isEmpty ? "square.and.arrow.up" : "paperplane.fill")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .disabled(!scope.canRun || model.isPosting)
    }

    /// The share sheet takes the place of the browser of the Mac, so the title says Share.
    private func title(_ scope: PostScope) -> String {
        let sites = scope.sites
        switch sites.count {
        case 0: return PostSongClipButton.title
        case 1: return scope.direct.isEmpty ? "Share to \(sites[0].name)" : "Post to \(sites[0].name)"
        default: return scope.direct.isEmpty ? "Share to \(sites.count) Sites" : "Post to \(sites.count) Sites"
        }
    }

    private func run() async {
        let browser = model.browserSites
        if !browser.isEmpty {
            model.shareToApps(browser)
            sharesVideo = true
        }
        await model.postSelected()
    }

    private var confirmTitle: String { "Post to \(PostScope.names(model.scope.direct)) now?" }

    private var confirmMessage: String {
        let scope = model.scope
        let accounts = scope.direct.compactMap { model.accountNames[$0] }
        let what = scope.withReply
            ? "The clip and a reply with the links go out as public posts"
            : "The clip goes out as a public post"
        var text = "\(what) from \(ListFormatter.localizedString(byJoining: accounts)). You can delete them later on this screen."
        if !scope.browser.isEmpty {
            text += " Then the share sheet opens for \(PostScope.names(scope.browser))."
        }
        return text
    }

    @ViewBuilder private var status: some View {
        let scope = model.scope
        VStack(alignment: .leading, spacing: 4) {
            if scope.tooLong.isEmpty {
                Text(phoneSummary(scope))
            } else {
                ErrorText(scope.summary)
            }
            if let message = model.message { Text(message) }
            if let error = model.errorMessage { ErrorText(error) }
        }
    }

    /// The summary of the Mac says "opens in your browser". On the iPhone, the share sheet opens.
    private func phoneSummary(_ scope: PostScope) -> String {
        guard !scope.checked.isEmpty else { return "Check the sites to post to." }
        guard !scope.sites.isEmpty else { return "The clip is posted on all checked sites." }
        var parts: [String] = []
        if !scope.direct.isEmpty {
            parts.append("Posts to \(PostScope.names(scope.direct))" + (scope.withReply ? ": the clip, then a reply with the links." : "."))
        }
        if !scope.browser.isEmpty {
            parts.append("Copies the text and shares the video to \(PostScope.names(scope.browser)).")
        }
        let login = scope.needsLogin
        if !login.isEmpty {
            parts.append("Log in to \(PostScope.names(login)) in Settings to post directly.")
        }
        if !scope.done.isEmpty { parts.append("The clip is on \(PostScope.names(scope.done)) already.") }
        return parts.joined(separator: " ")
    }
}

/// One site: the switch, the state of the post, the count, one next step and the menu.
private struct PhoneSiteRow: View {
    var site: SocialSite
    @Bindable var model: ShareModel
    var onOpen: () -> Void
    @Environment(\.openAccountSettings) private var openAccountSettings
    @State private var confirmsDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                SiteIcon(site: site, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(site.name).fontWeight(.semibold)
                    detail
                }
                Spacer(minLength: 4)
                menu
                Toggle(site.name, isOn: Binding(get: { model.isSelected(site) }, set: { model.setSelected(site, $0) }))
                    .labelsHidden()
            }
            // The second line shows only when it has the count or a next step.
            if showsCount || hasNextStep {
                HStack(spacing: 12) {
                    if showsCount { count }
                    Spacer(minLength: 0)
                    nextStep
                }
                .padding(.leading, 32)
            }
        }
        .confirmationDialog("Delete the \(site.name) post?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await model.deletePosts(on: site) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the clip post and its reply on \(site.name). The clip stays in the library.")
        }
    }

    private var showsCount: Bool { site.showsCount && model.isSelected(site) && model.needsPost(on: site) }
    private var hasNextStep: Bool { model.working[site] != nil || model.nextStep(on: site) != nil }

    @ViewBuilder private var detail: some View {
        if let status = model.summary?.postStatus(on: site) {
            PostStatusLabel(status: status, site: site, primaryTitle: status.needsAttention,
                            reason: PostRecovery.shortReason(for: status, on: site, isLoggedIn: model.postsDirectly(site)))
                .font(.caption)
        } else if model.opened.contains(site) {
            Text("Shared from the iPhone").font(.caption).foregroundStyle(.secondary)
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
        return "Shares the video. Paste the text."
    }

    private var count: some View {
        let count = model.count(on: site)
        let reply = model.replyCount(on: site)
        let tooLong = count > site.limit || (reply ?? 0) > site.limit
        let text = "\(count) / \(site.limit)" + (reply.map { " · reply \($0)" } ?? "")
        return Text(text)
            .font(.caption.monospacedDigit())
            .foregroundStyle(tooLong ? .orange : .secondary)
    }

    @ViewBuilder private var nextStep: some View {
        if let step = model.working[site] {
            PostStepLabel(step: step)
        } else {
            switch model.nextStep(on: site) {
            case .logIn:
                Button("Log In…") { openAccountSettings() }
                    .font(.callout)
                    .buttonStyle(.borderless)
            case .markPosted:
                Button("Mark as Posted") { model.markPosted(site) }
                    .font(.callout)
                    .buttonStyle(.borderless)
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
            Button("Open \(site.name)", systemImage: "arrow.up.right.square", action: onOpen)
            if post == nil || post?.status == .failed || post?.status == .pending {
                Button("Mark as Posted", systemImage: "checkmark.circle") { model.markPosted(site) }
            }
            if post?.status == .marked {
                Button("Mark as Not Posted", systemImage: "xmark.circle") { model.unmarkPosted(site) }
            }
            if model.canDelete(on: site) {
                Divider()
                Button("Delete Post…", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    .disabled(model.working[site] != nil)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .imageScale(.large)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("More for \(site.name)")
    }
}

/// The share sheet of iOS, for the video.
struct ActivitySheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
