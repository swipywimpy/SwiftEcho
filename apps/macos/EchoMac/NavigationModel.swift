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
    case player
}

/// Which screen is showing. Each route keeps its own stack of opened pages.
@MainActor
@Observable
final class NavigationModel {
    private static let routeKey = "mainRoute"

    private(set) var route: MainRoute
    private var paths: [MainRoute: [Destination]] = [:]

    @ObservationIgnored private let player: PlayerModel
    @ObservationIgnored private var feeds: [EchoFeedLink: FeedModel] = [:]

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
            closeUnusedFeeds()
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

    var currentFeed: FeedModel? {
        switch path.last {
        case .feed(let link): feed(for: link)
        case .player: nil
        case nil:
            switch route {
            case .home: player.home
            case .library: player.library
            case .search: nil
            }
        }
    }

    func open(_ link: EchoFeedLink) { path.append(.feed(link)) }

    func feed(for link: EchoFeedLink) -> FeedModel {
        if let feed = feeds[link] { return feed }
        let feed = player.openFeed(link)
        feeds[link] = feed
        return feed
    }

    private func closeUnusedFeeds() {
        let open = Set(paths.values.joined())
        for (link, feed) in feeds where !open.contains(.feed(link)) {
            feed.close()
            feeds[link] = nil
        }
    }
}
