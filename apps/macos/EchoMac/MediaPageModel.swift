import AppKit
import EchoKit
import Observation

/// An album, artist or playlist page, kept up to date by the engine.
@MainActor
@Observable
final class MediaPageModel {
    private(set) var state: EchoMediaState?
    let tracks: FeedModel
    /// Whatever else the extension shows on the page, such as an artist's albums.
    let related: FeedModel

    @ObservationIgnored private let page: EchoMediaPage
    @ObservationIgnored private var subscription: EchoSubscription?

    init(_ page: EchoMediaPage) {
        self.page = page
        tracks = FeedModel(page.tracks)
        related = FeedModel(page.related)
        subscription = page.observe { [weak self] state in
            MainActor.assumeIsolated { self?.state = state }
        }
    }

    func play(shuffle: Bool) { page.play(shuffle: shuffle) }
    func toggleLike() { page.toggleLike() }
    func toggleSave() { page.toggleSave() }
    func toggleFollow() { page.toggleFollow() }
    func startRadio() { page.startRadio() }
    func refresh() { page.refresh() }

    func copyLink() {
        page.fetchShareUrl { url in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url, forType: .string)
        }
    }

    func close() {
        subscription?.cancel()
        tracks.close()
        related.close()
        page.close()
    }
}
