import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    /// Where the pages are, so the floating player can centre itself over them.
    @State private var detailFrame = CGRect.zero
    @FocusState private var isSidebarFocused: Bool
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        @Bindable var player = player
        @Bindable var navigation = navigation
        // Always there, as in Music: once dragged shut, nothing would bring the sidebar back.
        NavigationSplitView(columnVisibility: .constant(.all)) {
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
            .toolbar(removing: .sidebarToggle)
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
            if player.hasMedia {
                MiniPlayerView()
                    .padding(.trailing, navigation.dockedPanelWidth)
                    .frame(width: detailFrame.width)
                    .offset(x: detailFrame.minX)
                    .allowsHitTesting(!navigation.showsPlayer)
                    .accessibilityHidden(navigation.showsPlayer)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            DockedPanel(kind: navigation.showsDockedPanel ? navigation.panel : nil, isOpen: navigation.isDockedPanelOpen)
        }
        .animation(.dockedPanel, value: navigation.isDockedPanelOpen)
        // Glides over everything else, which stays where it is.
        .overlay {
            GeometryReader { window in
                ZStack {
                    if navigation.showsVideoFullScreen {
                        FullScreenVideo().background { ClickShield() }.transition(.opacity)
                    } else if navigation.showsPlayer {
                        NowPlayingView()
                            // Fixed, as the safe area only counts once the player has reached it.
                            .padding(.top, window.safeAreaInsets.top)
                            // Keeps clicks from the page behind it.
                            .background { ClickShield() }
                            .background { PlayerBackdrop() }
                            .overlay(alignment: .topLeading) { HidePlayerButton() }
                            .overlay(alignment: .topTrailing) { PlayerVolume() }
                            .overlay(alignment: .bottomTrailing) { PlayerPanelButtons() }
                            .accessibilityAddTraits(.isModal)
                            // Everything in it moves as one.
                            .geometryGroup()
                            .transition(.offset(y: window.size.height + window.safeAreaInsets.top))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            }
        }
        .task(id: navigation.showsDockedPanel) {
            // Time for the panel's content to be laid out first.
            if navigation.showsDockedPanel { try? await Task.sleep(for: .milliseconds(30)) }
            // The full player covers it first.
            if navigation.showsPlayer { try? await Task.sleep(for: .milliseconds(350)) }
            if !Task.isCancelled { navigation.isDockedPanelOpen = navigation.showsDockedPanel }
        }
        .animation(.smooth(duration: 0.3), value: navigation.showsPlayer)
        .animation(.smooth(duration: 0.3), value: navigation.showsVideoFullScreen)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in
            navigation.showsVideoFullScreen = false
        }
        // Arrow keys would change the page underneath.
        .onChange(of: navigation.showsPlayer) { isSidebarFocused = !navigation.showsPlayer }
        .animation(.smooth(duration: 0.35), value: player.hasMedia)
        .onChange(of: player.selectedSource) { navigation.closeOpenedPages() }
        .modifier(FullScreenToolbar(isHidden: navigation.showsPlayer, isVideo: navigation.showsVideoFullScreen))
        // The player needs this much beside the panel, so a small window grows for it.
        .frame(minWidth: navigation.isDockedPanelOpen ? 960 : 760, minHeight: 500)
        .dropDestination(for: URL.self) { urls, _ in
            player.open(urls)
            return !urls.isEmpty
        }
        .fileImporter(
            isPresented: $player.isChoosingFiles,
            allowedContentTypes: [.audio, .movie],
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
        .showsExtensionLookup(inSettings: false)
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

/// In full screen the toolbar gets a strip of its own, in front of the full player. Hides that until the pointer
/// goes to the top.
private struct FullScreenToolbar: ViewModifier {
    let isHidden: Bool
    let isVideo: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.windowToolbarFullScreenVisibility(isHidden ? .onHover : .automatic)
        } else {
            content.toolbar(isVideo ? .hidden : .automatic, for: .windowToolbar)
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
                .clearsPlayer()
                .navigationDestination(for: Destination.self) { destination in
                    Group {
                        switch destination {
                        case .feed(let link): FeedView(feed: navigation.feed(for: link), title: link.title)
                        case .media(let link): MediaPageView(page: navigation.page(for: link), title: link.title)
                        }
                    }
                    .clearsPlayer()
                    // The full player leaves the toolbar in front of it.
                    .navigationBarBackButtonHidden(navigation.showsPlayer)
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
