import Foundation

// Selection in the Library grid, as in Finder and Photos (issue #68): click, ⌘-click, ⇧-click,
// the arrow keys and type-to-select. The view gives the order of the clips and the number of
// columns, so the tests can check the selection without a view.

extension LibraryModel {
    enum Move {
        case left, right, up, down
    }

    /// The IDs of the clips that the grid shows, in order.
    var visibleIDs: [Int64] { visible.compactMap(\.clip.id) }

    /// A click on a clip. ⌘ adds or removes the clip. ⇧ selects all clips from the anchor to it.
    func click(_ id: Int64, toggling: Bool = false, extending: Bool = false) {
        if extending, let anchor = anchorID, visibleIDs.contains(anchor) {
            selection = range(from: anchor, to: id)
            cursorID = id
        } else if toggling {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            anchorID = id
            cursorID = id
        } else {
            selectedClipID = id
        }
    }

    /// Moves the selection with an arrow key. With ⇧, the selection grows from the anchor.
    func move(_ move: Move, columns: Int, extending: Bool = false) {
        let ids = visibleIDs
        guard !ids.isEmpty else { return }
        let columns = max(1, columns)
        guard let cursor = cursorID, let index = ids.firstIndex(of: cursor) else {
            selectedClipID = move == .left || move == .up ? ids.last : ids.first
            return
        }
        let target: Int = switch move {
        case .left: index - 1
        case .right: index + 1
        case .up: index - columns
        case .down: index + columns
        }
        // Down from the last row goes to the last clip, as in Finder. Other moves out of the grid stop.
        let next: Int
        if ids.indices.contains(target) {
            next = target
        } else if move == .down, index / columns < (ids.count - 1) / columns {
            next = ids.count - 1
        } else {
            next = index
        }
        if extending, let anchor = anchorID, ids.contains(anchor) {
            selection = range(from: anchor, to: ids[next])
            cursorID = ids[next]
        } else {
            selectedClipID = ids[next]
        }
    }

    /// Selects the first clip whose song title starts with the typed letters. Case and accents
    /// do not count. When no title starts with them, the next title in alphabetical order is selected.
    func typeSelect(_ prefix: String) {
        let prefix = prefix.trimmingCharacters(in: .whitespaces)
        guard !prefix.isEmpty else { return }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let list = visible.compactMap { summary in summary.clip.id.map { ($0, summary.song.title) } }
        if let match = list.first(where: { $0.1.range(of: prefix, options: options.union(.anchored)) != nil }) {
            selectedClipID = match.0
            return
        }
        let later = list
            .filter { $0.1.compare(prefix, options: options) == .orderedDescending }
            .min { $0.1.compare($1.1, options: options) == .orderedAscending }
        if let later { selectedClipID = later.0 }
    }

    func selectAll() {
        selection = Set(visibleIDs)
        anchorID = visibleIDs.first
        cursorID = visibleIDs.last
    }

    private func range(from anchor: Int64, to id: Int64) -> Set<Int64> {
        let ids = visibleIDs
        guard let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: id) else { return [id] }
        return Set(ids[min(a, b)...max(a, b)])
    }
}
