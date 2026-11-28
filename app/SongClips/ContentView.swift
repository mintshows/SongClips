import CoreSpotlight
import SwiftUI

/// A place in the sidebar (issue #71). On the Mac a sidebar lists places, not actions, so
/// New Clip is a toolbar button and File › New Clip. A new clip opens in its own editor window (issue #70).
enum SidebarItem: Hashable {
    /// The Library, with one group: all clips, a post state or a format.
    case library(LibraryFilter)
    case browser
}

extension SidebarItem {
    /// A text for `@SceneStorage`, for example "library:format:9:16".
    var storageKey: String {
        switch self {
        case .browser: "browser"
        case .library(let filter):
            switch filter {
            case .all: "library:all"
            case .notPosted: "library:notPosted"
            case .posted: "library:posted"
            case .needsAttention: "library:needsAttention"
            case .format(let format): "library:format:\(format.rawValue)"
            }
        }
    }

    init?(storageKey: String) {
        let all: [SidebarItem] = [.browser]
            + (LibraryFilter.postStates + LibraryFilter.formats).map(SidebarItem.library)
        guard let item = all.first(where: { $0.storageKey == storageKey }) else { return nil }
        self = item
    }
}

struct ContentView: View {
    var database: AppDatabase

    @State private var selection: SidebarItem? = .library(.all)
    @State private var library: LibraryModel
    @State private var posting: PostingCenter
    @State private var browser: BrowserModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.renderQueue) private var renders

    // The state that comes back when the app opens again (issue #72).
    @SceneStorage("sidebar") private var storedSidebar = ""
    @SceneStorage("selectedClip") private var storedClip = 0
    @SceneStorage("librarySearch") private var storedSearch = ""
    @State private var didRestore = false
    /// Selects each clip that is done rendering (issue #89).
    @State private var newClips = NewClipSelection()
    /// A done clip to select when the Library has its record.
    @State private var pendingNewClip: Int64?

    init(database: AppDatabase, posting: PostingCenter) {
        self.database = database
        _posting = State(initialValue: posting)
        _library = State(initialValue: LibraryModel(database: database, posting: posting))
        _browser = State(initialValue: BrowserModel(database: database))
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Library") {
                    ForEach(LibraryFilter.postStates) { filter in
                        sidebarRow(filter)
                    }
                }
                // A format group shows when it has clips, as the media types in Photos.
                if !visibleFormats.isEmpty {
                    Section("Formats") {
                        ForEach(visibleFormats) { filter in
                            sidebarRow(filter)
                        }
                    }
                }
                Section("Post") {
                    Label("Post in Browser", systemImage: "globe")
                        .tag(SidebarItem.browser)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            switch selection ?? .library(.all) {
            case .library:
                LibraryView(model: library, onNewClip: newClip)
            case .browser:
                BrowserView(model: browser, summaries: library.summaries)
            }
        }
        .environment(\.openBrowserTab, OpenBrowserTabAction { site, url, clipId in
            browser.open(site, url: url, clipId: clipId, summaries: library.summaries)
            selection = .browser
        })
        .environment(\.postingCenter, posting)
        .focusedSceneValue(\.appActions, AppActions(
            show: { selection = $0 },
            importOldClips: {
                selection = .library(.all)
                Task { await library.importOldClips() }
            },
            isImporting: library.isImporting))
        .navigationTitle(AppInfo.name)
        .toolbar {
            // The main action of the app (#172). On macOS 26 the toolbar glass behind it is
            // hidden, so the violet capsule is the only shape.
            if #available(macOS 26, *) {
                newClipToolbarItem.sharedBackgroundVisibility(.hidden)
            } else {
                newClipToolbarItem
            }
            if let renders, !renders.jobs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    RenderJobsButton(queue: renders, onShow: showInLibrary)
                }
            }
        }
        .onChange(of: selection) { _, item in
            if case .library(let filter) = item { library.filter = filter }
            storedSidebar = item?.storageKey ?? ""
        }
        .onChange(of: library.searchText) { _, text in storedSearch = text }
        .onChange(of: library.selectedClipID) { _, id in
            if didRestore { storedClip = Int(id ?? 0) }
        }
        .onChange(of: library.summaries.isEmpty) { restoreSelectedClip() }
        .onAppear(perform: restore)
        .onReceive(NotificationCenter.default.publisher(for: .showClipInLibrary)) { note in
            if let id = note.object as? Int64 { showInLibrary(id) }
            AppServices.shared.clearPendingClip()
        }
        .opensNewClipRequests()
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            // A click on a clip in Spotlight.
            if let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
               let id = SpotlightIndex.clipID(from: identifier) {
                showInLibrary(id)
            }
        }
        .onChange(of: library.summaries, initial: true) { _, summaries in
            if !summaries.isEmpty { SpotlightIndex.shared.update(with: summaries) }
            if let id = pendingNewClip, summaries.contains(where: { $0.clip.id == id }) {
                pendingNewClip = nil
                library.reveal(id)
            }
        }
        .onChange(of: renders?.jobs.map(\.selectionMark) ?? []) { old, new in
            guard let id = newClips.update(from: old, to: new, selection: library.selection) else { return }
            selectNewClip(id, job: renders?.jobs.first { $0.clipId == id })
        }
        .task { await library.observe() }
        .task {
            // Issue #9: import the clips from the old scripts once, at first launch.
            let key = "didImportOldClips"
            // Not while unit tests run: the tests start the app, and the import changes the real library.
            guard !UserDefaults.standard.bool(forKey: key),
                  ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            await library.importOldClips(automatic: true)
            UserDefaults.standard.set(true, forKey: key)
            if library.notice != nil { selection = .library(.all) }
        }
        #if DEBUG
        .onAppear {
            // Test hook: -SCOpenLibrary YES opens the Library and selects the newest clip.
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary") { selection = .library(.all) }
            // Test hook: -SCLibraryGroup 9:16 opens the Library group of that format.
            if let format = UserDefaults.standard.string(forKey: "SCLibraryGroup").flatMap(ClipFormat.init(rawValue:)) {
                selection = .library(.format(format))
            }
            // Test hook: -SCOpenBrowser x|threads|instagram|facebook opens Post in Browser on that site.
            if let site = UserDefaults.standard.string(forKey: "SCOpenBrowser").flatMap(SocialSite.init(rawValue:)) {
                browser.selectedSite = site
                selection = .browser
            }
            // Test hook: -SCInitialSearch "text" opens an editor window with this search (issue #70).
            if let text = UserDefaults.standard.string(forKey: "SCInitialSearch") {
                openWindow(id: AppInfo.editorWindowID, value: EditorRequest(search: text))
            }
            DebugSnapshot.scheduleIfRequested()
            DebugMenuDump.scheduleIfRequested()
            DebugMenuDump.openMenuIfRequested()
            // Test hook: -SCOpenSettings YES opens the Settings window.
            if UserDefaults.standard.bool(forKey: "SCOpenSettings") { openSettings() }
            // Test hook: -SCOpenAbout YES opens the About window.
            if UserDefaults.standard.bool(forKey: "SCOpenAbout") { openWindow(id: AppInfo.aboutWindowID) }
        }
        .onChange(of: renders?.jobs.count) {
            // Test hook: -SCLibraryAfterMake YES opens the Library when a clip starts to render.
            if UserDefaults.standard.bool(forKey: "SCLibraryAfterMake") { selection = .library(.all) }
        }
        .onChange(of: library.summaries.first?.clip.id) { _, id in
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary"), library.selection.isEmpty {
                library.selectedClipID = id
            }
            // Test hook: -SCOpenClipWindow YES opens the newest clip in its own window.
            if UserDefaults.standard.bool(forKey: "SCOpenClipWindow"), let id {
                openWindow(id: AppInfo.clipWindowID, value: id)
            }
            // Test hook: -SCOpenBrowser also chooses the newest clip, so the post steps show.
            if UserDefaults.standard.string(forKey: "SCOpenBrowser") != nil, browser.clip == nil,
               let first = library.summaries.first {
                browser.choose(first)
            }
            if let first = library.summaries.first { debugSnapshotDetail(first) }
        }
        #endif
    }

    nonisolated static let newClipTitle = "Create New Clip"

    private var newClipToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button(action: newClip) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                    Text(Self.newClipTitle)
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(NewClipButtonStyle())
            .help("Make a new clip (⌘N)")
        }
    }

    /// Puts back the sidebar place and the search of the last run.
    private func restore() {
        if let item = SidebarItem(storageKey: storedSidebar) { selection = item }
        if !storedSearch.isEmpty { library.searchText = storedSearch }
        restoreSelectedClip()
        // A shortcut or the Services menu that launched the app.
        if let text = AppServices.shared.takePendingSearch() { startNewClip(search: text) }
        if let id = AppServices.shared.takePendingClip() { showInLibrary(id) }
    }

    /// Opens an editor window that searches for a song name or a link.
    private func startNewClip(search text: String) {
        openWindow(id: AppInfo.editorWindowID, value: EditorRequest(search: text))
    }

    /// Selects the clip of the last run when the clips are loaded.
    private func restoreSelectedClip() {
        guard !didRestore, !library.summaries.isEmpty else { return }
        didRestore = true
        let id = Int64(storedClip)
        if id != 0, library.summaries.contains(where: { $0.clip.id == id }) {
            library.selectedClipID = id
        }
    }

    /// Opens a new editor window for a new clip (issue #70).
    private func newClip() {
        openWindow(id: AppInfo.editorWindowID, value: EditorRequest())
    }

    /// The format groups with clips. The selected group stays, also when it becomes empty.
    private var visibleFormats: [LibraryFilter] {
        LibraryFilter.formats.filter { library.count(for: $0) > 0 || selection == .library($0) }
    }

    private func sidebarRow(_ filter: LibraryFilter) -> some View {
        Label(filter.title, systemImage: filter.symbol)
            .badge(library.count(for: filter))
            .tag(SidebarItem.library(filter))
    }

    /// Selects a clip that is done rendering. When the Library shows a group or a search that
    /// hides the new clip, it goes to All Clips. Another place in the sidebar stays.
    private func selectNewClip(_ id: Int64, job: RenderJob?) {
        if case .library(let filter) = selection, let job {
            let words = library.searchText.split(whereSeparator: \.isWhitespace)
            let text = "\(job.title) \(job.artist)"
            if !words.allSatisfy({ text.localizedStandardContains($0) }) { library.searchText = "" }
            if !filter.includes(job) { selection = .library(.all) }
        }
        if library.summaries.contains(where: { $0.clip.id == id }) {
            library.reveal(id)
        } else {
            // The library reads the new record a moment after the job is done.
            pendingNewClip = id
        }
    }

    /// Opens the Library and selects the clip, for example after a click on a notification.
    private func showInLibrary(_ id: Int64) {
        selection = .library(.all)
        library.filter = .all
        library.searchText = ""
        library.reveal(id)
    }
}

/// The Create New Clip button (#172): a 36-point violet capsule with exact padding (12 points
/// before the icon, 14 after the text). The system prominent styles add their own padding in
/// the toolbar, so the label touched the ends. The fill is `BrandFill`: white text on it has
/// a contrast of 6.1:1 (light) and 5.5:1 (dark).
struct NewClipButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(height: 36)
            .background(Capsule().fill(Color("BrandFill")))
            .overlay(Capsule().fill(.black.opacity(configuration.isPressed ? 0.15 : 0)))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

#Preview {
    if let database = try? AppDatabase.inMemory() {
        ContentView(database: database, posting: PostingCenter(database: database, accounts: AppAccounts()))
    }
}
