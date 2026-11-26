import SwiftUI

@main
struct SongClipsApp: App {
    /// The library database. Nil when it cannot open; the window then shows the error.
    private let database: Result<AppDatabase, Error> = Result { try AppDatabase.openShared() }

    var body: some Scene {
        WindowGroup(id: AppInfo.mainWindowID) {
            Group {
                switch database {
                case .success(let db):
                    ContentView(database: db).environment(\.appDatabase, db)
                case .failure(let error):
                    ContentUnavailableView("The library cannot open", systemImage: "exclamationmark.triangle",
                                           description: Text(error.localizedDescription))
                }
            }
            .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1240, height: 800)
        .windowToolbarStyle(.unified)
        .commands { AppCommands() }

        Settings {
            SettingsView()
        }
    }
}

extension EnvironmentValues {
    @Entry var appDatabase: AppDatabase? = nil
    /// The one posting center of the app, so all screens show the posts that go out now.
    @Entry var postingCenter: PostingCenter? = nil
}
