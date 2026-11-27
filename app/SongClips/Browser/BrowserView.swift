import SwiftUI
import WebKit

/// Screen 5: post in a built-in browser tab for X, Threads, Instagram and Facebook. Issue #16.
struct BrowserView: View {
    @Bindable var model: BrowserModel
    /// The library clips, newest first, for the clip menu.
    var summaries: [ClipSummary]

    var body: some View {
        let tab = model.tab(for: model.selectedSite)
        VStack(spacing: 0) {
            ClipBar(model: model, summaries: summaries)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider()
            SiteTabs(model: model)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            AddressBar(tab: tab)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            Divider()
            WebViewHost(webView: tab.webView)
                .overlay(alignment: .bottomTrailing) { NoticeView(tab: tab).padding(16) }
        }
        .navigationTitle("Post in Browser")
        // The Library sets no subtitle, so the subtitle goes away with this screen.
        .navigationSubtitle(model.clip.map(BrowserModel.menuTitle(of:)) ?? "")
        .onAppear {
            model.update(summaries: summaries)
            tab.loadHomeIfEmpty()
        }
        .onChange(of: model.selectedSite) { model.tab(for: model.selectedSite).loadHomeIfEmpty() }
        .onChange(of: summaries) { model.update(summaries: summaries) }
    }
}

/// The clip to post: drag it into the page, copy the text, and mark the post.
private struct ClipBar: View {
    @Bindable var model: BrowserModel
    var summaries: [ClipSummary]
    @State private var showsMarkSheet = false
    @State private var postURL = ""
    @State private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            if let clip = model.clip {
                ClipCover(summary: clip)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "film").font(.caption2).padding(2)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 3))
                    }
                    .onDrag {
                        model.videoURL.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
                    }
                    .help("Drag the video into the page")
                    .accessibilityLabel("Clip video. Drag it into the page.")
                VStack(alignment: .leading, spacing: 2) {
                    clipPicker
                    Text("When the site asks for a file, the app gives it this clip. You can also drag the cover into the page.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.copyText()
                    copied = true
                } label: {
                    Label(copied ? "Copied. Press ⌘V in the site" : "Copy Text", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .disabled(model.postText.isEmpty)
                .help(model.postText.isEmpty ? "This clip has no caption or links" : model.postText)
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(3))
                    copied = false
                }
                markButton
            } else {
                Image(systemName: "film").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    clipPicker
                    Text("Choose the clip to post. Or open a site from the Share screen of a clip.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(isPresented: $showsMarkSheet) {
            MarkPostedSheet(site: model.selectedSite, url: $postURL) {
                model.markPosted(on: model.selectedSite, url: postURL)
                showsMarkSheet = false
            } onCancel: {
                showsMarkSheet = false
            }
        }
    }

    /// A standard popup button with the clips. "None" is for no clip.
    private var clipPicker: some View {
        Picker("Clip:", selection: Binding(get: { model.clipId },
                                           set: { model.choose(clipId: $0, in: summaries) })) {
            Text("None").tag(Int64?.none)
            Divider()
            ForEach(model.menuClips(from: summaries), id: \.clip.id) { summary in
                Text(BrowserModel.menuTitle(of: summary)).tag(summary.clip.id)
            }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .disabled(summaries.isEmpty)
        .help("Choose the clip to post")
    }

    @ViewBuilder private var markButton: some View {
        let site = model.selectedSite
        if model.isPosted(on: site) {
            Menu {
                if let link = model.post(on: site)?.url.flatMap(URL.init(string:)) {
                    Link("View Post", destination: link)
                }
                if model.post(on: site)?.status == .marked {
                    Button("Mark as Not Posted") { model.unmarkPosted(on: site) }
                }
            } label: {
                Label("Posted on \(site.name)", systemImage: "checkmark.circle.fill")
            }
            .fixedSize()
        } else {
            Button {
                postURL = model.suggestedPostURL(for: site)
                showsMarkSheet = true
            } label: {
                Label("Mark as Posted", systemImage: "checkmark.circle")
            }
            .buttonStyle(.borderedProminent)
            .help("Record that the clip is posted on \(site.name)")
        }
    }
}

/// Asks for the address of the post. It is optional.
private struct MarkPostedSheet: View {
    var site: SocialSite
    @Binding var url: String
    var onMark: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mark as posted on \(site.name)").font(.headline)
            TextField("Address of the post (optional)", text: $url, prompt: Text("https://…"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 420)
            Text("With the address, the Library can open the post. Open the post in the tab first, and the address fills in.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 420, alignment: .leading)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button("Mark as Posted", action: onMark).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

/// The site tabs, with the post status of the clip on each site.
private struct SiteTabs: View {
    @Bindable var model: BrowserModel
    @State private var showsLoginHelp = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SocialSite.builtInBrowserSites) { site in
                let selected = model.selectedSite == site
                Button {
                    model.selectedSite = site
                } label: {
                    HStack(spacing: 6) {
                        SiteIcon(site: site, size: 15)
                        if !site.logoShowsName { Text(site.name) }
                        if model.clip != nil {
                            if model.isPosted(on: site) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    .accessibilityLabel("Posted")
                            } else {
                                Circle().fill(.orange).frame(width: 7, height: 7)
                                    .accessibilityLabel("Not posted")
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(selected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                                in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(site.logoShowsName ? site.name : "")
                .accessibilityLabel(accessibilityLabel(for: site))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            HelpLink { showsLoginHelp = true }
                .controlSize(.small)
                .help("About the logins")
                .popover(isPresented: $showsLoginHelp, arrowEdge: .bottom) {
                    Text("You stay logged in to each site between launches.")
                        .padding()
                }
                .padding(.leading, 6)
            Spacer()
        }
    }

    /// The name of the site, and the post status when a clip is chosen.
    private func accessibilityLabel(for site: SocialSite) -> String {
        guard model.clip != nil else { return site.name }
        return "\(site.name), \(model.isPosted(on: site) ? "posted" : "not posted")"
    }
}

/// Back, forward, reload, the page address, and Open in Safari.
private struct AddressBar: View {
    var tab: BrowserTab

    var body: some View {
        HStack(spacing: 8) {
            Button { tab.webView.goBack() } label: { Image(systemName: "chevron.backward") }
                .disabled(!tab.canGoBack)
                .help("Back")
                .accessibilityLabel("Back")
            Button { tab.webView.goForward() } label: { Image(systemName: "chevron.forward") }
                .disabled(!tab.canGoForward)
                .help("Forward")
                .accessibilityLabel("Forward")
            Button {
                if tab.isLoading { tab.webView.stopLoading() } else if tab.hasPage { tab.webView.reload() } else { tab.loadHomeIfEmpty() }
            } label: {
                Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
            }
            .help(tab.isLoading ? "Stop" : "Reload")
            .accessibilityLabel(tab.isLoading ? "Stop" : "Reload")
            Button {
                if let home = tab.site.homeURL { tab.load(home) }
            } label: { Image(systemName: "house") }
                .help("Go to the \(tab.site.name) home page")
                .accessibilityLabel("Home")

            Text(tab.url?.absoluteString ?? "")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))

            if tab.isLoading { ProgressView().controlSize(.small) }
            Button {
                if let url = tab.url { NSWorkspace.shared.open(url) }
            } label: {
                Image(systemName: "safari")
            }
            .disabled(tab.url == nil)
            .help("Open this page in your default browser")
            .accessibilityLabel("Open in default browser")
        }
        .buttonStyle(.borderless)
    }
}

/// A message from the tab, for example after the site asked for a file.
private struct NoticeView: View {
    var tab: BrowserTab

    var body: some View {
        if let text = tab.errorMessage ?? tab.notice {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tab.errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(tab.errorMessage == nil ? .green : .orange)
                Text(text).fixedSize(horizontal: false, vertical: true)
                Button {
                    tab.notice = nil
                    tab.errorMessage = nil
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Close the message")
            }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: 380, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .shadow(radius: 8)
            .task(id: text) {
                // The message about the file goes away after a while; an error stays.
                guard tab.errorMessage == nil else { return }
                try? await Task.sleep(for: .seconds(8))
                tab.notice = nil
            }
        }
    }
}

/// Shows a web view that a tab keeps, so the page stays when the view goes away.
private struct WebViewHost: NSViewRepresentable {
    var webView: WKWebView

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if webView.superview !== container { attach(to: container) }
    }

    private func attach(to container: NSView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
    }
}
