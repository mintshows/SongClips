import Foundation

/// When the Library inspector shows. It shows only while a clip is selected: it opens when a
/// selection starts and closes when the selection becomes empty. While a clip is selected, the
/// toolbar button opens and closes it. With no selection, the button is off.
enum LibraryInspector {
    /// True when the inspector shows. `userShows` is the choice of the toolbar button.
    static func isPresented(userShows: Bool, hasSelection: Bool, libraryIsEmpty: Bool) -> Bool {
        userShows && canToggle(hasSelection: hasSelection, libraryIsEmpty: libraryIsEmpty)
    }

    /// True when the toolbar button works.
    static func canToggle(hasSelection: Bool, libraryIsEmpty: Bool) -> Bool {
        hasSelection && !libraryIsEmpty
    }

    /// The choice of the toolbar button after the selection changes. A selection that starts
    /// opens the inspector. A change from one clip to another keeps the choice, so a closed
    /// inspector stays closed while the user moves through the clips.
    static func userShows(_ userShows: Bool, from old: Set<Int64>, to new: Set<Int64>) -> Bool {
        old.isEmpty && !new.isEmpty ? true : userShows
    }
}
