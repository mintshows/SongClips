import SwiftUI

/// The state of the posts on one site, as a short label. The Share screen and the Library use it.
struct PostStatusLabel: View {
    var status: SitePostStatus
    var site: SocialSite

    var body: some View {
        switch status {
        case .posted(let date):
            Label("Posted", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help(date.map { "Posted \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Posted")
        case .marked(let date):
            Label("Posted", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help("Posted in a browser" + (date.map { ", marked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""))
        case .replyFailed(let error):
            Label("Reply failed", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help((error ?? "The reply failed.") + " The clip post is on \(site.name). A new try sends only the reply.")
        case .failed(let error):
            Label("Failed", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help(error ?? "The post failed.")
        case .notFinished:
            Label("Not finished", systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(.orange)
                .help(SitePostStatus.notFinishedHelp(site))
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
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if step == nil, status?.needsAttention == true, let library {
                retryButton(library)
                    .controlSize(.small)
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

    /// The date of the post, or what went wrong.
    private var detail: String? {
        switch status {
        case .posted(let date): date.map { $0.formatted(date: .abbreviated, time: .shortened) }
        case .marked(let date): "Posted in a browser" + (date.map { " · \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")
        case .replyFailed(let error): "The clip post is online. The reply with the links is not. " + (error ?? "")
        case .failed(let error): error
        case .notFinished: SitePostStatus.notFinishedHelp(site)
        case nil: nil
        }
    }

    @ViewBuilder
    private func retryButton(_ library: LibraryModel) -> some View {
        let replyOnly = summary.isClipPosted(on: site)
        if !site.supportsDirectPosting {
            Button("Post Again…", action: onOpenShare)
                .help("Open the Share screen to post the clip to \(site.name) in a browser")
        } else if !isLoggedIn {
            Button("Log In to Retry…") { openSettings() }
                .help("Log in to \(site.name) in Settings, then retry")
        } else if library.needsShareScreen(summary, on: site) {
            Button("Retry…", action: onOpenShare)
                .help("Open the Share screen to write the caption, then post again")
        } else {
            Button(replyOnly ? "Post the Reply Again" : "Retry") {
                Task { await library.retry(summary, on: site) }
            }
            .help(replyOnly ? "Send the reply with the links under the clip post" : "Post the clip to \(site.name) again")
        }
    }

    private var menu: some View {
        Menu {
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
