import SwiftUI

// The menu bar of the app (issue #66). Each screen publishes its actions as a focused scene value,
// so a menu item acts on the screen in the front window. A menu item that cannot act now is off.

/// The keyboard shortcuts of the menu bar, in one place, so a test can find two that are the same.
enum AppShortcut: CaseIterable {
    case newClip, newWindow, importOldClips, showInFinder
    case editLyrics
    case startEarlier, startLater, startEarlierFine, startLaterFine
    case loudestPart, lyricsEarlier, lyricsLater, makeClip
    case postToSites, copyLinksPost, deleteClip, quickLook, openClipWindow
    case showLibrary, showBrowser

    var key: KeyEquivalent {
        switch self {
        case .newClip, .newWindow: "n"
        case .importOldClips: "i"
        case .showInFinder: "r"
        case .editLyrics: "l"
        case .startEarlier, .startEarlierFine: .leftArrow
        case .startLater, .startLaterFine: .rightArrow
        case .loudestPart: "l"
        case .lyricsEarlier: "["
        case .lyricsLater: "]"
        case .makeClip: .return
        case .postToSites: "p"
        case .copyLinksPost: "c"
        case .deleteClip: .delete
        case .quickLook: "y"
        // As Open in Finder. ⌘O is kept for a standard Open command.
        case .openClipWindow: .downArrow
        case .showLibrary: "1"
        case .showBrowser: "2"
        }
    }

    var modifiers: EventModifiers {
        switch self {
        case .newClip, .makeClip, .deleteClip, .quickLook, .openClipWindow, .showLibrary, .showBrowser: .command
        case .newWindow, .editLyrics, .startEarlier, .startLater, .lyricsEarlier, .lyricsLater: [.command, .option]
        case .importOldClips, .showInFinder, .loudestPart, .postToSites, .copyLinksPost: [.command, .shift]
        case .startEarlierFine, .startLaterFine: [.command, .option, .shift]
        }
    }

    var shortcut: KeyboardShortcut { KeyboardShortcut(key, modifiers: modifiers) }
}

// MARK: Actions of the screens

/// The actions of the main window.
struct AppActions {
    var show: (SidebarItem) -> Void
    var importOldClips: () -> Void
    var isImporting: Bool
}

/// The actions of the clip in an editor window (issue #70). They work when the audio is ready.
struct ClipScreenActions {
    var model: ClipModel
    var editLyrics: () -> Void
    var next: () -> Void

    @MainActor var isReady: Bool { model.phase == .ready }
}

/// The Make action of an editor window, or of Make Again in the Library.
struct StyleScreenActions {
    var make: () -> Void
}

/// The actions for the selected clips in the Library. Some actions work on one clip only.
struct LibraryActions {
    /// The selected clips. Never empty.
    var summaries: [ClipSummary]
    var postToSites: () -> Void
    var makeAgain: (ClipFormat?) -> Void
    var saveToPhotos: () -> Void
    var showInFinder: () -> Void
    var open: () -> Void
    /// Opens each selected clip in its own window.
    var openWindows: () -> Void
    var quickLook: () -> Void
    var delete: () -> Void

    /// The selected clip when only one is selected.
    var single: ClipSummary? { summaries.count == 1 ? summaries[0] : nil }
    var caption: String? { single?.clip.caption.flatMap { $0.isEmpty ? nil : $0 } }
}

extension FocusedValues {
    @Entry var appActions: AppActions?
    @Entry var clipScreen: ClipScreenActions?
    @Entry var styleScreen: StyleScreenActions?
    @Entry var libraryActions: LibraryActions?
}

extension View {
    func keyboardShortcut(_ shortcut: AppShortcut) -> some View {
        keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
    }
}

// MARK: Menus

struct AppCommands: Commands {
    @FocusedValue(\.appActions) private var app
    @FocusedValue(\.clipScreen) private var clip
    @FocusedValue(\.styleScreen) private var style
    @FocusedValue(\.libraryActions) private var library
    @Environment(\.openWindow) private var openWindow
    private let updater = AppUpdater.shared

    var body: some Commands {
        SidebarCommands()
        InspectorCommands()

        CommandGroup(replacing: .appInfo) {
            Button("About \(AppInfo.name)") { openWindow(id: AppInfo.aboutWindowID) }
            // Updates of the app (#176). Only builds with the updater show it.
            if updater.isAvailable {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }

        CommandGroup(replacing: .newItem) {
            // Each new clip opens in its own editor window (issue #70).
            Button("New Clip") { openWindow(id: AppInfo.editorWindowID, value: EditorRequest()) }
                .keyboardShortcut(.newClip)
            Button("New Window") { openWindow(id: AppInfo.mainWindowID) }
                .keyboardShortcut(.newWindow)
            Divider()
            Button("Import Old Clips…") { app?.importOldClips() }
                .keyboardShortcut(.importOldClips)
                .disabled(app == nil || app?.isImporting == true)
            Button("Show in Finder") { library?.showInFinder() }
                .keyboardShortcut(.showInFinder)
                .disabled(library == nil)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Edit Lyrics…") { clip?.editLyrics() }
                .keyboardShortcut(.editLyrics)
                .disabled(clip?.model.song == nil)
        }

        CommandGroup(before: .sidebar) {
            Button("Library") { app?.show(.library(.all)) }
                .keyboardShortcut(.showLibrary)
            Button("Post in Browser") { app?.show(.browser) }
                .keyboardShortcut(.showBrowser)
            Divider()
        }

        CommandMenu("Clip") {
            clipMenu
        }

        CommandMenu("Library") {
            libraryMenu
        }
    }

    @ViewBuilder
    private var clipMenu: some View {
        let ready = clip?.isReady == true
        Button(clip?.model.isPlaying == true ? "Stop" : "Play") { clip?.model.togglePlay() }
            .disabled(!ready)
        Divider()
        Button("Start 1 Second Earlier") { clip?.model.nudge(by: -1) }
            .keyboardShortcut(.startEarlier)
            .disabled(!ready)
        Button("Start 1 Second Later") { clip?.model.nudge(by: 1) }
            .keyboardShortcut(.startLater)
            .disabled(!ready)
        Button("Start 0.1 Second Earlier") { clip?.model.nudge(by: -0.1) }
            .keyboardShortcut(.startEarlierFine)
            .disabled(!ready)
        Button("Start 0.1 Second Later") { clip?.model.nudge(by: 0.1) }
            .keyboardShortcut(.startLaterFine)
            .disabled(!ready)
        Menu("Length") {
            ForEach(ClipModel.lengths, id: \.self) { seconds in
                Toggle("\(Int(seconds)) Seconds", isOn: Binding(
                    get: { clip?.model.length == min(seconds, clip?.model.duration ?? seconds) },
                    set: { _ in clip?.model.setLength(seconds) }))
            }
        }
        .disabled(!ready)
        Button("Move to the Loudest Part") { clip?.model.useLoudestPart() }
            .keyboardShortcut(.loudestPart)
            .disabled(!ready)
        if let model = clip?.model {
            Toggle("Fade In", isOn: Binding(get: { model.fadeIn }, set: { model.setFadeIn($0) }))
                .disabled(!ready)
            Toggle("Fade Out", isOn: Binding(get: { model.fadeOut }, set: { model.setFadeOut($0) }))
                .disabled(!ready)
        } else {
            Toggle("Fade In", isOn: .constant(false)).disabled(true)
            Toggle("Fade Out", isOn: .constant(false)).disabled(true)
        }
        Divider()
        Button("Lyrics 0.5 Second Earlier") { clip?.model.nudgeLyrics(by: -ClipModel.lyricsStep) }
            .keyboardShortcut(.lyricsEarlier)
            .disabled(!ready)
        Button("Lyrics 0.5 Second Later") { clip?.model.nudgeLyrics(by: ClipModel.lyricsStep) }
            .keyboardShortcut(.lyricsLater)
            .disabled(!ready)
        Divider()
        Button(style != nil ? "Make the Clip" : "Next: Make the Clip") {
            if let style { style.make() } else { clip?.next() }
        }
        .keyboardShortcut(.makeClip)
        .disabled(style == nil && !ready)
    }

    @ViewBuilder
    private var libraryMenu: some View {
        Button(library.map { $0.summaries.count > 1 ? "Open \($0.summaries.count) Clips in New Windows" : "Open in New Window" } ?? "Open in New Window") {
            library?.openWindows()
        }
        .keyboardShortcut(.openClipWindow)
        .disabled(library == nil)
        Button(library.map { $0.summaries.count > 1 ? "Open \($0.summaries.count) Videos" : "Open Video" } ?? "Open Video") {
            library?.open()
        }
        .disabled(library == nil)
        Button("Quick Look") { library?.quickLook() }
            .keyboardShortcut(.quickLook)
            .disabled(library == nil)
        Divider()
        Button("\(PostSongClipButton.title)…") { library?.postToSites() }
            .keyboardShortcut(.postToSites)
            .disabled(library?.single == nil)
        Button("Copy the Links Post") { library?.caption.map(copy) }
            .keyboardShortcut(.copyLinksPost)
            .disabled(library?.caption == nil)
        Button("Save to Photos") { library?.saveToPhotos() }
            .disabled(library == nil)
        if let single = library?.single, ClipDraft(remaking: single) != nil {
            Menu("Make Again") {
                ForEach(ClipFormat.allCases.filter { $0 != single.style.format }) { format in
                    Button("\(format.label) Copy") { library?.makeAgain(format) }
                }
                Divider()
                Button("In Another Style…") { library?.makeAgain(nil) }
            }
        } else {
            // A menu item that is off. A submenu does not show the off state in all cases.
            Button("Make Again") {}.disabled(true)
        }
        Divider()
        Button(LibraryModel.deleteName(count: library?.summaries.count ?? 1)) { library?.delete() }
            .keyboardShortcut(.deleteClip)
            .disabled(library == nil)
    }
}

