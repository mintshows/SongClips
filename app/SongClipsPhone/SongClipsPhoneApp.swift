import SwiftUI

/// Song Clips for iPhone (#202). A personal build, installed from Xcode; it is not on the App Store.
/// It uses the engine, library and models of the Mac app, with iPhone screens (#207).
@main
struct SongClipsPhoneApp: App {
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var appDelegate
    private let database: Result<AppDatabase, Error> = Result { try AppDatabase.openShared() }
    private let renders: RenderQueue?
    private let posting: PostingCenter?

    init() {
        renders = (try? database.get()).map(RenderQueue.app(database:))
        posting = (try? database.get()).map { PostingCenter(database: $0, accounts: AppAccounts()) }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            LibraryModel.emptyHoldingFolder()
        }
        // Start Python and yt-dlp now, so that the first search does not wait for them.
        Task.detached(priority: .utility) { _ = try? PythonRuntime.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            switch database {
            case .success(let db):
                if let renders, let posting {
                    PhoneRootView(database: db, renders: renders, posting: posting)
                }
            case .failure(let error):
                ContentUnavailableView("The library cannot open", systemImage: "exclamationmark.triangle",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}

/// The tabs of the app.
enum PhoneTab: Hashable {
    case newClip, library, settings
}

struct PhoneRootView: View {
    let database: AppDatabase
    let renders: RenderQueue
    let posting: PostingCenter

    @State private var tab: PhoneTab = .newClip
    /// A new value starts a new, empty New Clip screen.
    @State private var newClipID = UUID()
    /// The clip that the Library tab shows next.
    @State private var openClip: Int64?

    var body: some View {
        TabView(selection: $tab) {
            Tab("New Clip", systemImage: "plus.circle", value: .newClip) {
                FindScreen(database: database, queue: renders) {
                    tab = .library
                    newClipID = UUID()
                }
                .id(newClipID)
            }
            Tab("Library", systemImage: "square.grid.2x2", value: .library) {
                LibraryScreen(database: database, posting: posting, queue: renders, openClip: $openClip)
            }
            .badge(renders.activeJobs.count)
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsScreen()
            }
        }
        .environment(\.appDatabase, database)
        .environment(\.postingCenter, posting)
        .environment(\.renderQueue, renders)
        .environment(\.openAccountSettings) { tab = .settings }
        // A tap on a "The clip is ready" notification opens the clip.
        .onReceive(NotificationCenter.default.publisher(for: .showClipInLibrary)) { note in
            guard let id = note.object as? Int64 else { return }
            tab = .library
            openClip = id
        }
        #if DEBUG
        // Test hook: -SCTab library|settings opens that tab at launch.
        .onAppear {
            switch UserDefaults.standard.string(forKey: "SCTab") {
            case "library": tab = .library
            case "settings": tab = .settings
            default: break
            }
        }
        #endif
    }
}
