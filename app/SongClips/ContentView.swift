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
    @State private var selection: SidebarItem? = .newClip
    // Kept here, so the search stays when you visit another sidebar item.
    @State private var findModel = FindModel()
    @State private var newClipPath: [NewClipRoute] = []

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.symbol)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            switch selection ?? .newClip {
            case .newClip:
                NewClipFlow(model: findModel, path: $newClipPath)
            case .library:
                ContentUnavailableView("Library", systemImage: "square.grid.2x2",
                                       description: Text("Your clips. Coming in issue #8."))
            case .browser:
                ContentUnavailableView("Post in browser", systemImage: "globe",
                                       description: Text("Browser tabs for X, Facebook, Instagram and Threads. Coming in M2."))
            }
        }
        .navigationTitle(AppInfo.name)
        .tint(.orange)
    }
}

#Preview {
    ContentView()
}
