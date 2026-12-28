import EchoKit
import Observation

/// One feed screen's contents, kept up to date by the engine.
@MainActor
@Observable
final class FeedModel {
    private(set) var state: EchoFeedState?

    @ObservationIgnored private let feed: EchoFeed
    @ObservationIgnored private var subscription: EchoSubscription?

    init(_ feed: EchoFeed) {
        self.feed = feed
        subscription = feed.observe { [weak self] state in
            MainActor.assumeIsolated { self?.state = state }
        }
    }

    func selectTab(_ id: String) { feed.selectTab(id: id) }
    func refresh() { feed.refresh() }
    func retry() { feed.retry() }
    func retryNotice() { feed.retryNotice() }
    func loadMore() { feed.loadMore() }
    func setFilterText(_ text: String) { feed.setFilterText(text: text) }
    func submitFilter() { feed.submitFilter() }
    func play(_ card: EchoMediaCard) { feed.play(card: card) }
    func playNext(_ card: EchoMediaCard) { feed.playNext(card: card) }
    func addToQueue(_ card: EchoMediaCard) { feed.addToQueue(card: card) }
    func playAll(shuffle: Bool) { feed.playAll(shuffle: shuffle) }

    func close() {
        subscription?.cancel()
        feed.close()
    }
}
