import AppKit
import EchoKit
import Observation

/// Mirrors the engine's player state for SwiftUI. The engine delivers every callback on the main thread.
@MainActor
@Observable
final class PlayerModel {
    private(set) var hasMedia = false
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var artwork: NSImage?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var canGoNext = false
    private(set) var canGoPrevious = false
    private(set) var positionMs = 0.0
    private(set) var durationMs = 0.0
    private(set) var error: PlayerError?
    var isChoosingFiles = false
    var isExpanded = false

    struct PlayerError: Identifiable {
        let id: Int64
        let header: String
        let message: String
    }

    @ObservationIgnored private let engine: EchoMac
    @ObservationIgnored private var subscriptions: [EchoSubscription] = []
    @ObservationIgnored private var artworkUri: String?

    init() {
        guard let resources = Bundle.main.resourcePath else {
            fatalError("The app bundle has no Resources folder")
        }
        engine = EchoMac(
            resourceRoot: resources + "/compose-resources",
            dataName: Bundle.main.bundleIdentifier ?? "dev.brahmkshatriya.echo.mac"
        )
        subscriptions = [
            engine.observePlayer { [weak self] state in
                MainActor.assumeIsolated { self?.apply(state) }
            },
            engine.observeTimeline { [weak self] timeline in
                MainActor.assumeIsolated {
                    self?.positionMs = timeline.positionMs
                    self?.durationMs = timeline.durationMs
                }
            },
            engine.observeErrors { [weak self] errors in
                MainActor.assumeIsolated {
                    self?.error = errors.first.map {
                        PlayerError(id: $0.id, header: $0.header, message: $0.title)
                    }
                }
            },
        ]
    }

    func open(_ urls: [URL]) {
        let paths = urls.filter(\.isFileURL).map { $0.path(percentEncoded: false) }
        engine.playLocalFiles(paths: paths) { started in
            if !started.boolValue { NSSound.beep() }
        }
    }

    func togglePlayPause() { engine.togglePlayPause() }
    func next() { engine.next() }
    func previous() { engine.previous() }
    func seek(toMs position: Double) { engine.seekTo(positionMs: position) }
    func setAppInForeground(_ foreground: Bool) { engine.setAppInForeground(foreground: foreground) }

    func dismissError() {
        guard let error else { return }
        engine.dismissError(id: error.id)
    }

    func shutdown(onFinished: @escaping () -> Void) {
        subscriptions.forEach { $0.cancel() }
        subscriptions = []
        engine.shutdown(onFinished: onFinished)
    }

    private func apply(_ state: EchoPlayerState) {
        hasMedia = state.hasMedia
        title = state.title
        artist = state.artist
        album = state.album
        isPlaying = state.isPlaying
        isLoading = state.isLoading
        canGoNext = state.canGoNext
        canGoPrevious = state.canGoPrevious
        if artworkUri != state.artworkUri {
            artworkUri = state.artworkUri
            artwork = state.artworkUri
                .flatMap(URL.init(string:))
                .flatMap { $0.isFileURL ? NSImage(contentsOf: $0) : nil }
        }
    }
}
