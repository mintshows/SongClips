import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case newClip = "New clip"
    case library = "Library"
    case browser = "Post in browser"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .newClip: "plus"
        case .library: "square.grid.2x2"
        case .browser: "globe"
        }
    }
}

struct ContentView: View {
    var database: AppDatabase

    @State private var selection: SidebarItem? = .newClip
    // Kept here, so the search stays when you visit another sidebar item.
    @State private var findModel = FindModel()
    @State private var newClipPath: [NewClipRoute] = []
    @State private var library: LibraryModel
    @State private var posting: PostingCenter
    @State private var browser: BrowserModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.renderQueue) private var renders

    init(database: AppDatabase) {
        self.database = database
        let posting = PostingCenter(database: database, accounts: AppAccounts())
        _posting = State(initialValue: posting)
        _library = State(initialValue: LibraryModel(database: database, posting: posting))
        _browser = State(initialValue: BrowserModel(database: database))
    }

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.symbol)
                    .badge(item == .library ? library.summaries.count : 0)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            switch selection ?? .newClip {
            case .newClip:
                NewClipFlow(model: findModel, path: $newClipPath)
            case .library:
                LibraryView(model: library) {
                    newClipPath.removeAll()
                    selection = .newClip
                }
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
            newClip: {
                newClipPath.removeAll()
                selection = .newClip
            },
            show: { selection = $0 },
            importOldClips: {
                selection = .library
                Task { await library.importOldClips() }
            },
            isImporting: library.isImporting))
        .navigationTitle(AppInfo.name)
        .toolbar {
            if let renders, !renders.jobs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    RenderJobsButton(queue: renders, onShow: showInLibrary)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showClipInLibrary)) { note in
            if let id = note.object as? Int64 { showInLibrary(id) }
        }
        .tint(.orange)
        .task { await library.observe() }
        .task {
            // Issue #9: import the clips from the old scripts once, at first launch.
            let key = "didImportOldClips"
            // Not while unit tests run: the tests start the app, and the import changes the real library.
            guard !UserDefaults.standard.bool(forKey: key),
                  ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            await library.importOldClips(automatic: true)
            UserDefaults.standard.set(true, forKey: key)
            if library.notice != nil { selection = .library }
        }
        #if DEBUG
        .onAppear {
            // Test hook: -SCOpenLibrary YES opens the Library and selects the newest clip.
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary") { selection = .library }
            // Test hook: -SCOpenBrowser x|threads|instagram|facebook opens Post in Browser on that site.
            if let site = UserDefaults.standard.string(forKey: "SCOpenBrowser").flatMap(SocialSite.init(rawValue:)) {
                browser.selectedSite = site
                selection = .browser
            }
            DebugSnapshot.scheduleIfRequested()
            DebugMenuDump.scheduleIfRequested()
            DebugMenuDump.openMenuIfRequested()
            // Test hook: -SCOpenSettings YES opens the Settings window.
            if UserDefaults.standard.bool(forKey: "SCOpenSettings") { openSettings() }
        }
        .onChange(of: renders?.jobs.count) {
            // Test hook: -SCLibraryAfterMake YES opens the Library when a clip starts to render.
            if UserDefaults.standard.bool(forKey: "SCLibraryAfterMake") { selection = .library }
        }
        .onChange(of: library.summaries.first?.clip.id) { _, id in
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary"), library.selection.isEmpty {
                library.selectedClipID = id
            }
            if let first = library.summaries.first { debugSnapshotDetail(first) }
        }
        #endif
    }

    /// Opens the Library and selects the clip, for example after a click on a notification.
    private func showInLibrary(_ id: Int64) {
        selection = .library
        library.filter = .all
        library.searchText = ""
        library.selectedClipID = id
    }
}

#Preview {
    if let database = try? AppDatabase.inMemory() {
        ContentView(database: database)
    }
}
