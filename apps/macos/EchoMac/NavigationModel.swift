import EchoKit
import Observation
import SwiftUI

/// The same destinations as the engine's `MainRoute`.
enum MainRoute: String, CaseIterable, Identifiable {
    case search, home, library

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
        case .library: "music.note.square.stack"
        }
    }
}

enum Destination: Hashable {
    case feed(EchoFeedLink)
    case media(EchoMediaLink)
    case player
}

/// Which screen is showing. Each route keeps its own stack of opened pages.
@MainActor
@Observable
final class NavigationModel {
    private static let routeKey = "mainRoute"

    private(set) var route: MainRoute
    private var paths: [MainRoute: [Destination]] = [:]
    /// Shows beside the full player or the pages.
    private(set) var panel: PanelKind?
    var settingsTab = SettingsTab.general

    @ObservationIgnored private let player: PlayerModel
    @ObservationIgnored private var feeds: [EchoFeedLink: FeedModel] = [:]
    @ObservationIgnored private var pages: [EchoMediaLink: MediaPageModel] = [:]

    init(player: PlayerModel) {
        self.player = player
        route = UserDefaults.standard.string(forKey: Self.routeKey).flatMap(MainRoute.init) ?? .home
    }

    /// The sidebar's selection. Choosing a route also closes the full player.
    var selection: MainRoute? {
        get { route }
        set {
            guard let newValue else { return }
            showsPlayer = false
            route = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.routeKey)
        }
    }

    var path: [Destination] {
        get { paths[route] ?? [] }
        set {
            paths[route] = newValue
            closeUnusedPages()
        }
    }

    var showsPlayer: Bool {
        get { path.last == .player }
        set {
            if newValue, !showsPlayer {
                path.append(.player)
            } else if !newValue, showsPlayer {
                path.removeLast()
            }
        }
    }

    var showsDockedPanel: Bool { panel != nil && player.hasMedia && !showsPlayer }

    /// Follows `showsDockedPanel` once the panel's content is ready to slide in.
    var isDockedPanelOpen = false
    var dockedPanelWidth: Double { isDockedPanelOpen ? DockedPanel.width : 0 }

    func toggle(_ kind: PanelKind) { panel = panel == kind ? nil : kind }

    var canRefresh: Bool { path.last != .player }

    func refresh() {
        switch path.last {
        case .feed(let link): feed(for: link).refresh()
        case .media(let link): page(for: link).refresh()
        case .player: break
        case nil:
            switch route {
            case .home: player.home.refresh()
            case .library: player.library.refresh()
            case .search: player.search.results.refresh()
            }
        }
    }

    /// Goes to the Search screen with the field ready to type in.
    func startSearch() {
        selection = .search
        path = []
        player.search.wantsFocus = true
    }

    /// Opened pages belong to the extension they came from, so switching leaves them behind.
    func closeOpenedPages() {
        for route in MainRoute.allCases { paths[route] = paths[route]?.filter { $0 == .player } }
        closeUnusedPages()
    }

    func open(_ link: EchoFeedLink) { path.append(.feed(link)) }

    /// Also closes the full player, which may be where the link was. Does nothing on the page itself.
    func open(_ link: EchoMediaLink) {
        var path = path
        if path.last == .player { path.removeLast() }
        if path.last != .media(link) { path.append(.media(link)) }
        self.path = path
    }

    func feed(for link: EchoFeedLink) -> FeedModel {
        if let feed = feeds[link] { return feed }
        let feed = player.openFeed(link)
        feeds[link] = feed
        return feed
    }

    func page(for link: EchoMediaLink) -> MediaPageModel {
        if let page = pages[link] { return page }
        let page = player.openMedia(link)
        pages[link] = page
        return page
    }

    private func closeUnusedPages() {
        let open = Set(paths.values.joined())
        for (link, feed) in feeds where !open.contains(.feed(link)) {
            feed.close()
            feeds[link] = nil
        }
        for (link, page) in pages where !open.contains(.media(link)) {
            page.close()
            pages[link] = nil
        }
    }
}
