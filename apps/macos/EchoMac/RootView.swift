import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    /// Where the pages are, so the floating player can centre itself over them.
    @State private var detailFrame = CGRect.zero
    @FocusState private var isSidebarFocused: Bool
    @Environment(\.controlActiveState) private var windowState
    @State private var columns = NavigationSplitViewVisibility.automatic
    /// What to go back to after the full player, which has the window to itself.
    @State private var columnsBeforePlayer = NavigationSplitViewVisibility.automatic

    var body: some View {
        @Bindable var player = player
        @Bindable var navigation = navigation
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $navigation.selection) {
                ForEach(MainRoute.allCases) { route in
                    Label {
                        Text(route.title)
                    } icon: {
                        // The focused row is filled with the tint, which would hide the icon.
                        let isFilled = isSidebarFocused && windowState == .key && navigation.selection == route
                        Image(systemName: route.symbol)
                            .foregroundStyle(isFilled ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                    }
                }
            }
            .focused($isSidebarFocused)
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
            .toolbar(removing: navigation.showsPlayer ? .sidebarToggle : nil)
        } detail: {
            DetailView()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("window")) } action: { detailFrame = $0 }
        }
        // With keyboard navigation on, the player's first button would start out focused.
        .defaultFocus($isSidebarFocused, true)
        .onAppear { isSidebarFocused = true }
        .coordinateSpace(.named("window"))
        // One player above everything, so it stays put while pages change beneath it.
        .overlay(alignment: .bottomLeading) {
            if player.hasMedia, !navigation.showsPlayer {
                MiniPlayerView()
                    .frame(width: detailFrame.width)
                    .offset(x: detailFrame.minX)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            if let panel = navigation.panel, player.hasMedia, !navigation.showsPlayer {
                FloatingPanel(kind: panel)
                    .padding(.trailing, 20)
                    .padding(.top, 4)
                    .padding(.bottom, MiniPlayerView.height + 31)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: navigation.panel)
        .animation(.smooth(duration: 0.35), value: navigation.showsPlayer)
        .onChange(of: navigation.showsPlayer, initial: true) { _, showsPlayer in
            if showsPlayer { columnsBeforePlayer = columns }
            withAnimation { columns = showsPlayer ? .detailOnly : columnsBeforePlayer }
        }
        .animation(.smooth(duration: 0.35), value: player.hasMedia)
        .onChange(of: player.selectedSource) { navigation.closeOpenedPages() }
        .frame(minWidth: 760, minHeight: 500)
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
        // On a view of its own, because each view only honours one importer.
        .background {
            Color.clear.fileImporter(
                isPresented: $player.isChoosingExtension,
                allowedContentTypes: [UTType(filenameExtension: PlayerModel.extensionSuffix) ?? .data],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result { urls.forEach(player.addExtension) }
            }
        }
        .showsExtensionMessages(at: .top)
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

/// Sits at the foot of the sidebar, where Music keeps the account.
private struct SidebarFooter: View {
    var body: some View {
        VStack(spacing: 12) {
            SourcePicker()
            AccountRow()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct SourcePicker: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var player = player
        Menu {
            Picker("Extension", selection: $player.selectedSource) {
                ForEach(player.sources, id: \.id) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Add Extension…", systemImage: "plus") { player.isChoosingExtension = true }
            Button("Manage Extensions…", systemImage: "gearshape") {
                player.extensions.selection = player.selectedSource
                navigation.settingsTab = .extensions
                openSettings()
            }
        } label: {
            Label(
                player.pendingExtensions > 0
                    ? "Adding…" : player.sources.first(where: \.isSelected)?.name ?? "Extensions",
                systemImage: "puzzlepiece.extension.fill"
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .help("Choose which extension to browse")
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
                .clearsMiniPlayer()
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .feed(let link):
                        FeedView(feed: navigation.feed(for: link), title: link.title).clearsMiniPlayer()
                    case .media(let link):
                        MediaPageView(page: navigation.page(for: link), title: link.title).clearsMiniPlayer()
                    case .player:
                        NowPlayingView()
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
            FeedView(feed: player.home, title: "Home", isMainScreen: true)
        case .library:
            FeedView(feed: player.library, title: "Library", isMainScreen: true)
        case .search:
            SearchView(search: player.search)
        }
    }
}
