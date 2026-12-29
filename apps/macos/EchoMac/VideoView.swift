import AVFoundation
import SwiftUI

/// A video in the full player, where the cover would be.
struct VideoPane: View {
    @Environment(NavigationModel.self) private var navigation
    let video: PlayerModel.Video
    @State private var isHovered = false

    var body: some View {
        VideoPicture(player: video.player)
            .aspectRatio(video.size.width / video.size.height, contentMode: .fit)
            .background(.black)
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .bottomTrailing) {
                Button("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") {
                    navigation.enterVideoFullScreen()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 13, weight: .semibold))
                .buttonStyle(PlayerButtonStyle(size: 32))
                .clearGlass(in: .circle)
                .help("Full Screen")
                .padding(12)
                .opacity(isHovered ? 1 : 0)
            }
            .contentShape(.rect)
            .onTapGesture(count: 2) { navigation.enterVideoFullScreen() }
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

/// Only the video, with controls that leave when the pointer rests. Songs in between show their cover.
struct FullScreenVideo: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    /// Changes with every movement of the pointer.
    @State private var lastMove = Date.now
    @State private var isPointerResting = false
    @State private var isOnControls = false

    private var showsControls: Bool { !isPointerResting || !player.isPlaying || isOnControls }

    var body: some View {
        ZStack {
            Color.black
            if let video = player.video {
                VideoPicture(player: video.player)
            } else {
                ArtworkView(image: player.artwork).frame(maxWidth: 440, maxHeight: 440)
            }
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { navigation.leaveVideoFullScreen() }
        .overlay(alignment: .bottom) {
            controls
                .opacity(showsControls ? 1 : 0)
                .animation(.easeInOut(duration: 0.25), value: showsControls)
        }
        .onContinuousHover { phase in
            if case .active = phase { lastMove = .now }
        }
        .task(id: lastMove) {
            isPointerResting = false
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            isPointerResting = true
            if !showsControls { NSCursor.setHiddenUntilMouseMoves(true) }
        }
        .environment(\.colorScheme, .dark)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.title).font(.title2.bold())
                    if !player.artist.isEmpty { Text(player.artist).font(.title3).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer()
            }
            SeekBar()
            ZStack {
                HStack(spacing: 18) {
                    ShuffleButton()
                    TransportControls()
                    RepeatButton()
                }
                HStack {
                    PlayerVolume()
                    Spacer()
                    Button("Leave Full Screen", systemImage: "arrow.down.right.and.arrow.up.left") {
                        navigation.leaveVideoFullScreen()
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14, weight: .semibold))
                    .buttonStyle(PlayerButtonStyle(size: 34))
                    .clearGlass(in: .circle)
                    .keyboardShortcut(.cancelAction)
                    .help("Leave Full Screen")
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 90)
        .padding(.bottom, 28)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        .onHover { isOnControls = $0 }
    }
}

/// Draws what the engine's player shows, without distorting it.
struct VideoPicture: NSViewRepresentable {
    @Environment(PlayerModel.self) private var model
    let player: AVPlayer
    var gravity = AVLayerVideoGravity.resizeAspect

    func makeNSView(context: Context) -> Picture { Picture(gravity: gravity) }

    func updateNSView(_ view: Picture, context: Context) {
        guard view.picture.player !== player else { return }
        view.picture.player = player
        view.stopShowing = model.showVideo()
    }

    static func dismantleNSView(_ view: Picture, coordinator: ()) {
        view.picture.player = nil
        view.stopShowing = nil
    }

    final class Picture: NSView {
        let picture = AVPlayerLayer()
        /// Tells the engine that nothing shows the video any more.
        var stopShowing: (() -> Void)? { didSet { oldValue?() } }

        init(gravity: AVLayerVideoGravity) {
            super.init(frame: .zero)
            picture.videoGravity = gravity
            // Without this the picture trails behind when the window changes size.
            picture.actions = ["bounds": NSNull(), "position": NSNull()]
            layer = picture
            wantsLayer = true
            setAccessibilityElement(true)
            setAccessibilityRole(.image)
            setAccessibilityLabel("Video")
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        /// SwiftUI handles the clicks.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Small copies of what a video shows, to pick colours from.
@MainActor
final class VideoSampler {
    static let width = 96, height = 54
    private let item: AVPlayerItem
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ])

    init(_ item: AVPlayerItem) {
        self.item = item
        item.add(output)
    }

    func stop() { item.remove(output) }

    /// The current picture. Nil until there is one.
    func image() -> NSImage? {
        guard let pixels = pixels(), let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        let image = CGImage(
            width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
        return image.map { NSImage(cgImage: $0, size: .zero) }
    }

    /// The current picture as 0xAARRGGBB pixels. Nil until there is one.
    func pixels() -> Data? {
        guard let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              CVPixelBufferGetWidth(buffer) == Self.width, CVPixelBufferGetHeight(buffer) == Self.height else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        return (0..<Self.height).reduce(into: Data(capacity: Self.width * Self.height * 4)) { data, row in
            data.append(Data(bytes: base + row * stride, count: Self.width * 4))
        }
    }
}
