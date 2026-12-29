import AVFoundation
import AppKit
import Combine
import EchoKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Mirrors the engine's player state for SwiftUI. The engine delivers every callback on the main thread.
@MainActor
@Observable
final class PlayerModel {
    private(set) var hasMedia = false
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var artwork: NSImage?
    /// Echo's colours for the artwork. Kept while the next cover loads, so the player changes colour only once.
    private(set) var coverColors: CoverColors?
    private(set) var trackKey: String?
    private(set) var albumLink: EchoMediaLink?
    private(set) var artistLinks: [EchoMediaLink] = []
    private(set) var sources: [EchoSource] = []
    private(set) var musicFolders: EchoMusicFolders?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var canGoNext = false
    private(set) var canGoPrevious = false
    private(set) var isShuffled = false
    private(set) var repeatMode = EchoRepeatMode.off
    private(set) var volume = 1.0
    private(set) var entryId: Int32 = -1
    private(set) var canLike = false
    private(set) var isLiked = false
    private(set) var canStartRadio = false
    private(set) var canShare = false
    private(set) var audioQuality: EchoAudioQuality?
    private(set) var audioOutputs: EchoAudioOutputs?
    /// Set while what plays has a picture. Extensions don't always say so, which is why the player itself is asked.
    private(set) var video: Video?
    /// Echo's colours for what the video shows, while `followVideoColors` runs.
    private(set) var videoColors: CoverColors?
    private(set) var queue: [EchoQueueItem] = []
    /// Nil until lyrics are first shown.
    private(set) var lyrics: EchoLyricsState?
    private(set) var positionMs = 0.0
    private(set) var durationMs = 0.0
    private(set) var sourceTitle: String?
    @ObservationIgnored private var positionDate = Date.now
    private(set) var error: PlayerError?
    var isChoosingFiles = false
    var isChoosingFolder = false
    var isChoosingExtension = false
    /// How many extensions are being added right now.
    private(set) var pendingExtensions = 0

    struct Video: Equatable {
        let player: AVPlayer
        let size: CGSize
    }

    struct PlayerError: Identifiable {
        let id: Int64
        let header: String
        let message: String
    }

    @ObservationIgnored private let engine: EchoMac
    @ObservationIgnored private var subscriptions: [EchoSubscription] = []
    @ObservationIgnored private var videoSize: AnyCancellable?
    @ObservationIgnored private var lyricsSubscription: EchoSubscription?
    @ObservationIgnored private var lyricsViewers = 0
    @ObservationIgnored private var artworkUri: String?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private(set) lazy var home = FeedModel(engine.home)
    @ObservationIgnored private(set) lazy var library = FeedModel(engine.library)
    /// For songs without a cover, made from the app's orange.
    @ObservationIgnored private(set) lazy var plainColors = CoverColors(engine.plainColors(seed: Int32(bitPattern: 0xFFFF_9500)))
    @ObservationIgnored private(set) lazy var fluid = engine.fluid
    @ObservationIgnored let settings: SettingsModel
    @ObservationIgnored let extensions: ExtensionsModel
    @ObservationIgnored private(set) lazy var search = SearchModel(engine.search)

    init() {
        guard let resources = Bundle.main.resourcePath else {
            fatalError("The app bundle has no Resources folder")
        }
        engine = EchoMac(
            resourceRoot: resources + "/compose-resources",
            dataName: Bundle.main.bundleIdentifier ?? "dev.swipywimpy.swiftecho"
        )
        settings = SettingsModel(engine.settings)
        extensions = ExtensionsModel(engine.extensions)
        subscriptions = [
            engine.observePlayer { [weak self] state in
                MainActor.assumeIsolated { self?.apply(state) }
            },
            engine.observeTimeline { [weak self] timeline in
                MainActor.assumeIsolated {
                    self?.positionMs = timeline.positionMs
                    self?.positionDate = .now
                    self?.durationMs = timeline.durationMs
                }
            },
            engine.observeQueue { [weak self] queue in
                MainActor.assumeIsolated { self?.queue = queue }
            },
            engine.observeAudioQuality { [weak self] quality in
                MainActor.assumeIsolated { self?.audioQuality = quality }
            },
            engine.observeAudioOutputs { [weak self] outputs in
                MainActor.assumeIsolated { self?.audioOutputs = outputs }
            },
            engine.observeVideoPlayer { [weak self] player in
                MainActor.assumeIsolated { self?.watchVideo(of: player) }
            },
            engine.observeErrors { [weak self] errors in
                MainActor.assumeIsolated {
                    self?.error = errors.first.map {
                        PlayerError(id: $0.id, header: $0.header, message: $0.title)
                    }
                }
            },
            engine.observeSources { [weak self] sources in
                MainActor.assumeIsolated { self?.sources = sources }
            },
            engine.observeMusicFolders { [weak self] folders in
                MainActor.assumeIsolated { self?.musicFolders = folders }
            },
        ]
    }

    private func watchVideo(of player: AVPlayer?) {
        guard let player else {
            videoSize = nil
            video = nil
            return
        }
        videoSize = player.publisher(for: \.currentItem)
            .map { item in
                item?.publisher(for: \.presentationSize).eraseToAnyPublisher() ?? Just(.zero).eraseToAnyPublisher()
            }
            .switchToLatest()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in
                MainActor.assumeIsolated {
                    self?.video = size.width > 0 && size.height > 0 ? Video(player: player, size: size) : nil
                }
            }
    }

    /// Looks at the video every other second, until cancelled.
    func followVideoColors() async {
        videoColors = nil
        guard let video, let item = video.player.currentItem else { return }
        let sampler = VideoSampler(item)
        defer { sampler.stop() }
        while !Task.isCancelled {
            let pixels = sampler.pixels()
            if let pixels {
                engine.coverColors(
                    pixels: pixels, width: Int32(VideoSampler.width), height: Int32(VideoSampler.height)
                ) { [weak self] colors in
                    MainActor.assumeIsolated {
                        if let self, self.video == video, let colors { self.videoColors = CoverColors(colors) }
                    }
                }
            }
            // The first picture takes a moment to arrive.
            try? await Task.sleep(for: .seconds(pixels == nil ? 0.2 : 2))
        }
    }

    /// Call the result once the video is off the screen.
    func showVideo() -> () -> Void { engine.showVideo().cancel }

    /// Plays audio and video files and adds extension packages.
    func open(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        let packages = files.filter { Self.extensionSuffixes.contains($0.pathExtension.lowercased()) }
        packages.forEach(addExtension)
        let paths = files.filter { !packages.contains($0) }.map { $0.path(percentEncoded: false) }
        if paths.isEmpty, !packages.isEmpty { return }
        engine.playLocalFiles(paths: paths) { started in
            if !started.boolValue { NSSound.beep() }
        }
    }

    func togglePlayPause() { engine.togglePlayPause() }
    func next() { engine.next() }
    func previous() { engine.previous() }
    func seek(toMs position: Double) { engine.seekTo(positionMs: position) }
    func toggleShuffle() { engine.toggleShuffle() }
    func cycleRepeatMode() { engine.cycleRepeatMode() }
    func toggleLike() { engine.toggleLike() }
    func startRadio() { engine.startTrackRadio() }
    func copyLink() { engine.fetchTrackUrl(onUrl: NSPasteboard.copy) }
    func selectAudioQuality(_ id: String) { engine.selectAudioQuality(id: id) }
    /// Nil follows the system.
    func selectAudioOutput(_ id: String?) { engine.selectAudioOutput(id: id) }
    func selectAutoAudioQuality() { engine.selectAutoAudioQuality() }
    func setVolume(_ volume: Double) { engine.setVolume(volume: Float(volume)) }
    func setAppInForeground(_ foreground: Bool) { engine.setAppInForeground(foreground: foreground) }

    var selectedSource: String {
        get { sources.first(where: \.isSelected)?.id ?? "" }
        set { engine.selectSource(id: newValue) }
    }
    /// The sandboxed kind, and the native kind for Macs, which can draw its own interface.
    nonisolated static let extensionSuffixes = ["ewasm", "edylib"]
    static let extensionTypes = extensionSuffixes.compactMap { UTType(filenameExtension: $0) }

    func addExtension(_ url: URL) {
        pendingExtensions += 1
        engine.installExtension(path: url.path(percentEncoded: false)) { [weak self] in
            MainActor.assumeIsolated { self?.pendingExtensions -= 1 }
        }
    }

    func addMusicFolder(_ url: URL) { engine.addMusicFolder(path: url.path(percentEncoded: false)) }
    func removeMusicFolder(_ folder: EchoMusicFolder) { engine.removeMusicFolder(id: folder.id) }
    func openMedia(_ link: EchoMediaLink) -> MediaPageModel { MediaPageModel(engine.openMedia(link: link)) }
    func openFeed(_ link: EchoFeedLink) -> FeedModel { FeedModel(engine.openFeed(link: link)) }

    /// The position between the engine's updates, for smooth animation.
    func position(at date: Date) -> Double {
        guard isPlaying, !isLoading else { return positionMs }
        return positionMs + min(max(date.timeIntervalSince(positionDate), 0), 1.5) * 1000
    }

    func playQueueItem(_ item: EchoQueueItem) { engine.playQueueItem(id: item.id) }
    func moveQueueItem(_ item: EchoQueueItem, to index: Int) { engine.moveQueueItem(id: item.id, toIndex: Int32(index)) }
    func removeQueueItem(_ item: EchoQueueItem) { engine.removeQueueItem(id: item.id) }
    func clearUpcoming() { engine.clearUpcoming() }
    func loadMoreQueue() { engine.loadMoreQueue() }

    /// Lyrics load only while something shows them. Moving between panels overlaps, hence the count.
    func startLyrics() {
        lyricsViewers += 1
        guard lyricsSubscription == nil else { return }
        lyricsSubscription = engine.lyrics.observe { [weak self] state in
            MainActor.assumeIsolated { self?.lyrics = state }
        }
    }

    func stopLyrics() {
        lyricsViewers -= 1
        guard lyricsViewers == 0 else { return }
        lyricsSubscription?.cancel()
        lyricsSubscription = nil
    }

    func selectLyrics(_ key: String) { engine.lyrics.select(key: key) }

    func dismissError() {
        guard let error else { return }
        engine.dismissError(id: error.id)
    }

    func shutdown(onFinished: @escaping () -> Void) {
        lyricsSubscription?.cancel()
        subscriptions.forEach { $0.cancel() }
        subscriptions = []
        settings.close()
        extensions.close()
        engine.shutdown(onFinished: onFinished)
    }

    private func apply(_ state: EchoPlayerState) {
        entryId = state.entryId
        sourceTitle = state.sourceTitle
        hasMedia = state.hasMedia
        title = state.title
        artist = state.artist
        album = state.album
        isPlaying = state.isPlaying
        isLoading = state.isLoading
        canGoNext = state.canGoNext
        canGoPrevious = state.canGoPrevious
        trackKey = state.trackKey
        albumLink = state.albumLink
        artistLinks = state.artistLinks
        isShuffled = state.isShuffled
        repeatMode = state.repeatMode
        volume = Double(state.volume)
        canLike = state.canLike
        isLiked = state.isLiked
        canStartRadio = state.canStartRadio
        canShare = state.canShare
        if artworkUri != state.artworkUri {
            artworkUri = state.artworkUri
            loadArtwork(state.artworkUri, headers: state.artworkHeaders)
        }
    }

    private func loadArtwork(_ uri: String?, headers: [String: String]) {
        artworkTask?.cancel()
        guard let uri else {
            artwork = nil
            coverColors = nil
            return
        }
        artworkTask = Task { [weak self, engine] in
            let image = await ArtworkLoader.shared.image(uri, headers: headers, maxPixels: 1024)
            guard !Task.isCancelled else { return }
            self?.artwork = image
            guard let sample = await image?.colorSample(), !Task.isCancelled else {
                self?.coverColors = nil
                return
            }
            engine.coverColors(
                pixels: sample.pixels, width: Int32(sample.width), height: Int32(sample.height)
            ) { [weak self] colors in
                MainActor.assumeIsolated {
                    guard let self, self.artworkUri == uri else { return }
                    self.coverColors = colors.map(CoverColors.init)
                }
            }
        }
    }
}

struct CoverColors: Equatable {
    /// For dark and for light surroundings.
    let dark: Color
    let light: Color
    /// Fills the player in the Colorful style.
    let background: Color
    let fluid: EchoFluidColors

    init(_ colors: EchoCoverColors) {
        dark = Color(argb: colors.dark)
        light = Color(argb: colors.light)
        background = Color(argb: colors.background)
        fluid = colors.fluid
    }
}

extension Color {
    init(argb: Int32) {
        func channel(_ shift: Int32) -> Double { Double((argb >> shift) & 0xFF) / 255 }
        self.init(red: channel(16), green: channel(8), blue: channel(0))
    }
}

extension NSPasteboard {
    static func copy(_ text: String) {
        general.clearContents()
        general.setString(text, forType: .string)
    }
}

private extension NSImage {
    /// Enough of the image to judge its colours by, as 0xAARRGGBB pixels. Echo's palette looks at 112 x 112 too.
    func colorSample() async -> (pixels: Data, width: Int, height: Int)? {
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return await Task.detached {
            let scale = min(112 / Double(max(image.width, image.height)), 1)
            let width = max(Int(Double(image.width) * scale), 1), height = max(Int(Double(image.height) * scale), 1)
            var pixels = Data(count: width * height * 4)
            let isDrawn = pixels.withUnsafeMutableBytes { buffer in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                ) else { return false }
                context.interpolationQuality = .medium
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            return isDrawn ? (pixels, width, height) : nil
        }.value
    }
}
