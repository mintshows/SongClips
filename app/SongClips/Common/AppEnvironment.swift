import SwiftUI

extension Notification.Name {
    /// Opens a clip in the Library. The object is the clip ID (Int64).
    static let showClipInLibrary = Notification.Name("SongClips.showClipInLibrary")
}

/// The shared objects of the app in the SwiftUI environment, for the Mac and the iPhone.
extension EnvironmentValues {
    @Entry var appDatabase: AppDatabase? = nil
    /// The one posting center of the app, so all screens show the posts that go out now.
    @Entry var postingCenter: PostingCenter? = nil
    /// The one render queue of the app (issue #69).
    @Entry var renderQueue: RenderQueue? = nil
    /// Opens the account logins. The Mac uses its Settings window; the iPhone sets this (#209).
    @Entry var openAccountSettings: () -> Void = {}
}
