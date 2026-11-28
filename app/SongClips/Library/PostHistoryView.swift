import SwiftUI

/// The state of the posts on one site, as a short label. The Share screen and the Library use it.
struct PostStatusLabel: View {
    var status: SitePostStatus
    var site: SocialSite
    /// True shows the title in the primary color, false in the secondary color. Only the symbol
    /// has the color of the state, so the text is easy to read in both modes.
    var primaryTitle = true
    /// A short reason after the title of a failed post, for example "Not logged in".
    var reason: String?

    var body: some View {
        Label {
            Text(reason.map { "\(title) · \($0)" } ?? title).foregroundStyle(primaryTitle ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .help(help)
    }

    private var title: String {
        switch status {
        case .posted, .marked: "Posted"
        case .replyFailed: "Reply failed"
        case .failed: "Failed"
        case .notFinished: "Not finished"
        }
    }

    private var symbol: String {
        switch status {
        case .posted, .marked: "checkmark.circle.fill"
        case .replyFailed, .failed: "exclamationmark.triangle.fill"
        case .notFinished: "clock.badge.exclamationmark"
        }
    }

    private var color: Color { status.needsAttention ? .orange : .green }

    private var help: String {
        switch status {
        case .posted(let date):
            date.map { "Posted \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Posted"
        case .marked(let date):
            "Posted in a browser" + (date.map { ", marked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")
        case .replyFailed(let error):
            (error ?? "The reply failed.") + " The clip post is on \(site.name). A new try sends only the reply."
        case .failed(let error):
            error ?? "The post failed."
        case .notFinished:
            SitePostStatus.notFinishedHelp(site)
        }
    }
}

extension SitePostStatus {
    static func notFinishedHelp(_ site: SocialSite) -> String {
        "The app stopped before \(site.name) answered. Look on \(site.name) before you post again, so the clip does not go out two times."
    }
}

/// A post that goes out now: a small spinner and the step.
struct PostStepLabel: View {
    var step: String

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(step).font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// The posts of a clip in the Library detail panel: one row for each site, with Retry and
/// Delete (issue #17).
struct PostHistoryList: View {
    var summary: ClipSummary
    /// Nil in the debug picture: the rows then have no actions.
    var library: LibraryModel?
    /// Opens the Share screen of the clip.
    var onOpenShare: () -> Void

    var body: some View {
        if summary.postedSites.isEmpty {
            Text("Not posted yet.").foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(summary.postedSites, id: \.self) { site in
                    PostHistoryRow(site: site, summary: summary, library: library, onOpenShare: onOpenShare)
                }
            }
        }
    }
}

private struct PostHistoryRow: View {
    var site: SocialSite
    var summary: ClipSummary
    var library: LibraryModel?
    var onOpenShare: () -> Void

    @Environment(\.openSettings) private var openSettings
    // A login or logout in Settings changes these, so the row shows the new actions.
    @AppStorage(BlueskyLogin.handleKey) private var blueskyHandle = ""
    @AppStorage(MastodonLogin.accountKey) private var mastodonAccount = ""
    @State private var confirmsDelete = false
    @State private var confirmsRemove = false

    private var status: SitePostStatus? { summary.postStatus(on: site) }
    private var step: String? { summary.clip.id.flatMap { library?.posting.step(clipId: $0, site: site) } }
    private var isLoggedIn: Bool { library?.accountName(for: site) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                SiteIcon(site: site, size: 15)
                Text(site.name).fontWeight(.medium)
                Spacer(minLength: 4)
                if let step {
                    PostStepLabel(step: step)
                } else if let status {
                    PostStatusLabel(status: status, site: site)
                        .labelStyle(.titleAndIcon)
                }
                if library != nil { menu }
            }
            if step == nil, let detail {
                if let library, let recovery {
                    // The reason and the one button for the next step, on one line when they fit.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            detailText(detail).fixedSize()
                            Spacer(minLength: 0)
                            button(recovery.action, library)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            detailText(detail)
                            button(recovery.action, library)
                        }
                    }
                    .controlSize(.small)
                } else {
                    detailText(detail)
                }
            }
        }
        .font(.callout)
        .confirmationDialog("Delete the \(site.name) post?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) {
                Task { await library?.deletePosts(summary, on: site) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the clip post and its reply on \(site.name). The clip stays in the library.")
        }
        .confirmationDialog("Remove the \(site.name) record?", isPresented: $confirmsRemove) {
            Button("Remove", role: .destructive) { library?.removeHistory(summary, on: site) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(status?.isOnline == true
                 ? "The library forgets this post. The post stays on \(site.name)."
                 : "The library forgets this post.")
        }
    }

    /// The next step for a post that needs attention. Nil for a post that is online.
    private var recovery: PostRecovery? {
        guard let status, status.needsAttention, let library else { return nil }
        return PostRecovery.choose(site: site, status: status, isLoggedIn: isLoggedIn,
                                   needsShareScreen: library.needsShareScreen(summary, on: site))
    }

    /// The date of the post, or what went wrong in one line. For a post that needs attention,
    /// the reason agrees with the button. The status label keeps the error of the site as help.
    private var detail: String? {
        switch status {
        case .posted(let date): return date.map { $0.formatted(date: .abbreviated, time: .shortened) }
        case .marked(let date): return "Posted in a browser" + (date.map { " · \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")
        case .replyFailed, .failed, .notFinished: return recovery?.reason ?? status.map { PostRecovery.reason(for: $0, on: site) }
        case nil: return nil
        }
    }

    /// The date is metadata, so it is small and secondary. The reason of a post that needs
    /// attention tells the user what to do, so it is primary, as easy to read as the status.
    private func detailText(_ text: String) -> some View {
        let isReason = status?.needsAttention == true
        return Text(text)
            .font(isReason ? .callout : .caption)
            .foregroundStyle(isReason ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ action: PostRecovery.Action, _ library: LibraryModel) -> some View {
        Button(action.title) {
            switch action {
            case .postInBrowser, .openShare: onOpenShare()
            case .logInToRetry: openSettings()
            case .retry, .retryReply: Task { await library.retry(summary, on: site) }
            }
        }
        .help(help(action))
    }

    private func help(_ action: PostRecovery.Action) -> String {
        switch action {
        case .postInBrowser: "Open the Share screen to post the clip to \(site.name) in a browser"
        case .logInToRetry: "Open Settings to log in to \(site.name). Then the post can go out again."
        case .openShare: "Open the Share screen to write the caption, then post again"
        case .retry: "Post the clip to \(site.name) again"
        case .retryReply: "Send the reply with the links under the clip post"
        }
    }

    private var menu: some View {
        Menu {
            if let library, let retry = recovery?.retryAfterLogin {
                // After a new login, the button still asks for a login: the record keeps the old error.
                button(retry, library).disabled(step != nil)
                Divider()
            }
            if let url = summary.postURL(on: site) {
                Link("View Post", destination: url)
                Button("Copy Link") { copy(url.absoluteString) }
                Divider()
            }
            if summary.hasDirectPost(on: site) {
                Button("Delete Post…", role: .destructive) { confirmsDelete = true }
                    .disabled(!isLoggedIn || step != nil)
            }
            Button("Remove from History…") { confirmsRemove = true }
                .disabled(step != nil)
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
