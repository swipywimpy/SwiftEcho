import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        @Bindable var player = player
        @Bindable var navigation = navigation
        NavigationSplitView {
            List(selection: $navigation.selection) {
                ForEach(MainRoute.allCases) { route in
                    Label(route.title, systemImage: route.symbol)
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 280)
        } detail: {
            DetailView()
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
}

private struct DetailView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        @Bindable var navigation = navigation
        @Bindable var player = player
        NavigationStack(path: $navigation.path) {
            RouteView(route: navigation.route)
                .miniPlayerBar()
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .feed(let link):
                        FeedView(feed: navigation.feed(for: link), title: link.title).miniPlayerBar()
                    case .player:
                        NowPlayingView().navigationTitle("Now Playing")
                    }
                }
        }
        .id(navigation.route)
        // Not next to the other importer: a view only honours one.
        .fileImporter(isPresented: $player.isChoosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { player.addMusicFolder(url) }
        }
    }
}

private struct RouteView: View {
    @Environment(PlayerModel.self) private var player
    let route: MainRoute

    var body: some View {
        switch route {
        case .home:
            FeedView(feed: player.home, title: "Home", showsSources: true)
        case .library:
            FeedView(feed: player.library, title: "Library", showsSources: true)
        case .search:
            ContentUnavailableView(
                "Search",
                systemImage: route.symbol,
                description: Text("This screen isn’t built yet.")
            )
            .navigationTitle("Search")
        }
    }
}
