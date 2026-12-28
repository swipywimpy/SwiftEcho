import SwiftUI
import UniformTypeIdentifiers

/// The same destinations as the engine's `MainRoute`.
enum MainRoute: String, CaseIterable, Identifiable {
    case home, search, library

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .search: "Search"
        case .library: "Library"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .search: "magnifyingglass"
        case .library: "bookmark"
        }
    }
}

struct RootView: View {
    @Environment(PlayerModel.self) private var player
    @SceneStorage("mainRoute") private var route = MainRoute.home

    var body: some View {
        @Bindable var player = player
        NavigationSplitView {
            List(selection: selection) {
                ForEach(MainRoute.allCases) { route in
                    Label(route.title, systemImage: route.symbol)
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 280)
        } detail: {
            DetailView(route: route)
        }
        .frame(minWidth: 700, minHeight: 480)
        .dropDestination(for: URL.self) { urls, _ in
            player.open(urls)
            return !urls.isEmpty
        }
        .fileImporter(
            isPresented: $player.isChoosingFiles,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { player.open(urls) }
        }
        .alert(
            player.error?.header ?? "",
            isPresented: Binding(
                get: { player.error != nil },
                set: { if !$0 { player.dismissError() } }
            ),
            presenting: player.error
        ) { _ in
            Button("OK") { player.dismissError() }
        } message: { error in
            Text(error.message)
        }
    }

    /// Choosing a destination also closes the full player, which covers the detail column.
    private var selection: Binding<MainRoute?> {
        Binding(
            get: { route },
            set: {
                guard let newRoute = $0 else { return }
                route = newRoute
                player.isExpanded = false
            }
        )
    }
}

private struct DetailView: View {
    @Environment(PlayerModel.self) private var player
    let route: MainRoute

    private var showsFullPlayer: Bool { player.isExpanded && player.hasMedia }

    var body: some View {
        ZStack {
            if showsFullPlayer {
                NowPlayingView()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                RouteView(route: route)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if player.hasMedia { MiniPlayerView() }
                    }
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: showsFullPlayer)
        .navigationTitle(showsFullPlayer ? "Now Playing" : route.title)
        .toolbar {
            if showsFullPlayer {
                ToolbarItem(placement: .navigation) {
                    Button("Close Player", systemImage: "chevron.down") { player.isExpanded = false }
                        .help("Close Player")
                }
            }
        }
    }
}

/// Stands in for the destinations until their screens exist.
private struct RouteView: View {
    @Environment(PlayerModel.self) private var player
    let route: MainRoute

    var body: some View {
        ContentUnavailableView {
            Label(route.title, systemImage: route.symbol)
        } description: {
            Text("This screen isn’t built yet. You can still play audio files.")
        } actions: {
            Button("Open Audio…") { player.isChoosingFiles = true }
        }
    }
}
