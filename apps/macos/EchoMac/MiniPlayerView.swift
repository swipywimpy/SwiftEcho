import EchoKit
import SwiftUI

extension View {
    /// Lets a page scroll clear of the floating player, and end where the docked panel starts.
    /// For each page rather than their stack, which gives opened pages the full width regardless.
    func clearsPlayer() -> some View { modifier(PlayerClearance()) }
}

private struct PlayerClearance: ViewModifier {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @State private var fullWidth = 0.0

    func body(content: Content) -> some View {
        content
            .environment(\.fullPageWidth, fullWidth)
            .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.hasMedia {
                Color.clear.frame(height: MiniPlayerView.height + 32).allowsHitTesting(false)
            }
        }
        .padding(.trailing, navigation.dockedPanelWidth)
        .modifier(ToolbarGap(width: navigation.dockedPanelWidth))
        // Opened pages do not take part in the window's animation.
        .animation(.dockedPanel, value: navigation.isDockedPanelOpen)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { fullWidth = $0 }
    }
}

/// Passes every step of the panel's movement on to the toolbar, which has no animations of its own to follow it with.
private struct ToolbarGap: ViewModifier, Animatable {
    @Environment(NavigationModel.self) private var navigation
    var width: Double

    var animatableData: Double {
        get { width }
        set { width = newValue }
    }

    func body(content: Content) -> some View {
        content.onChange(of: width, initial: true) { navigation.toolbarGap = max(width, 0) }
    }
}

extension EnvironmentValues {
    /// How wide the page is without the docked panel. Zero until it is known.
    @Entry var fullPageWidth = 0.0
}

extension Animation {
    /// Moves the docked panel, the page and the player together.
    static let dockedPanel = Animation.smooth(duration: 0.3)
}

/// Floats over every page, which scrolls behind it.
struct MiniPlayerView: View {
    static let height = 54.0

    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @State private var isCoverHovered = false
    @State private var isScrubbing = false

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 0) {
                ShuffleButton(isCompact: true)
                TransportControls(isCompact: true)
                RepeatButton(isCompact: true)
            }
            nowPlaying
            HStack(spacing: 6) {
                PanelButton(kind: .lyrics)
                PanelButton(kind: .queue)
                VolumeButton()
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(height: Self.height)
        .playerGlass(in: .capsule)
        // Stops clicks between the controls from reaching the page behind the glass.
        .background { ClickShield().clipShape(.capsule).contentShape(.capsule) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
        .frame(maxWidth: 700)
        .padding(.horizontal, 20)
        .padding(.bottom, 19)
    }

    private var byline: String {
        [player.artist, player.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    /// As tall for a video as for a cover, and as wide as the video's shape makes it.
    @ViewBuilder private var cover: some View {
        if let video = player.video {
            // Only the very widest videos end up less tall.
            let scale = min(34 / video.size.height, 90 / video.size.width)
            VideoPicture(player: video.player)
                .frame(width: video.size.width * scale, height: video.size.height * scale)
                .clipShape(.rect(cornerRadius: 4))
        } else {
            ArtworkView(image: player.artwork, cornerRadius: 4).frame(width: 34, height: 34)
        }
    }

    private var nowPlaying: some View {
        HStack(spacing: 8) {
            Button { navigation.showsPlayer = true } label: {
                cover
                    .overlay {
                        if isCoverHovered, !isScrubbing {
                            RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.45))
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
            }
            .buttonStyle(.plain)
            .onHover { hovering in withAnimation(.smooth(duration: 0.2)) { isCoverHovered = hovering } }
            .help("Show Full Player")
            .accessibilityLabel("Show Full Player")
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(player.title).fontWeight(.semibold)
                    if player.isLiked {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Liked")
                    }
                }
                if !byline.isEmpty { Text(byline).font(.system(size: 12)).opacity(0.9) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            TrackMenu()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // While skipping, only a blurred trace is left behind the times, as in Music.
        .blur(radius: isScrubbing ? 3.5 : 0)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0.28),
                    .init(color: isScrubbing ? .clear : .black, location: 0.5),
                ],
                startPoint: .top, endPoint: .bottom
            )
            // Leaves room for the blur.
            .padding(.horizontal, -12)
        }
        .opacity(isScrubbing ? 0.45 : 1)
        .allowsHitTesting(!isScrubbing)
        // Runs along the foot of the bar, from the artwork to the menu.
        .overlay(alignment: .bottom) {
            SeekBar(style: isScrubbing ? .scrubbing : .line, isScrubbing: $isScrubbing)
        }
        .animation(.smooth(duration: 0.2), value: isScrubbing)
        .animation(.smooth(duration: 0.3), value: player.video)
    }
}

/// Keeps the slider out of the bar until it is needed.
private struct VolumeButton: View {
    @Environment(PlayerModel.self) private var player
    @State private var isOpen = false

    var body: some View {
        Button("Volume", systemImage: player.volume > 0 ? "speaker.wave.3.fill" : "speaker.slash.fill") {
            isOpen.toggle()
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 15))
        .buttonStyle(PlayerButtonStyle())
        .help("Volume")
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            VolumeSlider().frame(width: 180).padding(16)
        }
    }
}

/// Where the playing track can lead.
struct TrackMenu: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    private var isEmpty: Bool {
        navigation.showsPlayer && player.albumLink == nil && player.artistLinks.isEmpty
            && !player.canStartRadio && !player.canShare
    }

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            PageLinks(album: player.albumLink, artists: player.artistLinks)
            if player.canStartRadio || player.canShare {
                Divider()
                if player.canStartRadio {
                    Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") { player.startRadio() }
                }
                if player.canShare {
                    Button("Copy Link", systemImage: "link") { player.copyLink() }
                }
            }
            if !navigation.showsPlayer {
                Divider()
                Button("Show Full Player") { navigation.showsPlayer = true }
            }
        }
        .disabled(isEmpty)
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PlayerButtonStyle())
        .fixedSize()
        .help("More")
    }
}

/// "Go to" menu items, shared by the player and the track menus.
struct PageLinks: View {
    @Environment(NavigationModel.self) private var navigation
    let album: EchoMediaLink?
    let artists: [EchoMediaLink]

    var body: some View {
        if let album {
            Button("Go to Album", systemImage: "square.stack") { navigation.open(album) }
        }
        if artists.count == 1 {
            Button("Go to Artist", systemImage: "music.mic") { navigation.open(artists[0]) }
        } else if !artists.isEmpty {
            Menu("Go to Artist", systemImage: "music.mic") {
                ForEach(artists, id: \.self) { artist in
                    Button(artist.title) { navigation.open(artist) }
                }
            }
        }
    }
}

/// Takes the clicks that would otherwise reach what is behind.
struct ClickShield: View {
    var body: some View {
        Button("") {}.buttonStyle(Style()).focusable(false).accessibilityHidden(true)
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Color.clear.contentShape(.rect) }
    }
}
