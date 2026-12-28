import EchoKit
import SwiftUI

extension View {
    /// Lets a page scroll clear of the floating player.
    func clearsMiniPlayer() -> some View { modifier(MiniPlayerClearance()) }
}

private struct MiniPlayerClearance: ViewModifier {
    @Environment(PlayerModel.self) private var player

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if player.hasMedia {
                Color.clear.frame(height: MiniPlayerView.height + 32).allowsHitTesting(false)
            }
        }
    }
}

/// Floats over every page, which scrolls behind it.
struct MiniPlayerView: View {
    static let height = 60.0

    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @State private var isCenterHovered = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsVolume: true).frame(minWidth: 660, maxWidth: 780)
            bar(showsVolume: false)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    private func bar(showsVolume: Bool) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                ShuffleButton()
                TransportControls(isCompact: true)
                RepeatButton()
            }
            nowPlaying
            if showsVolume { VolumeSlider().frame(width: 120) }
        }
        .padding(.leading, 14)
        .padding(.trailing, showsVolume ? 22 : 16)
        .frame(height: Self.height)
        .clearGlass(in: .capsule)
        // Stops clicks between the controls from reaching the page behind the glass.
        .background { Button("") {}.buttonStyle(ClickShield()).accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
    }

    private var byline: String {
        [player.artist, player.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    private var nowPlaying: some View {
        HStack(spacing: 11) {
            Button { navigation.showsPlayer = true } label: {
                ArtworkView(image: player.artwork, cornerRadius: 7)
                    .frame(width: 42, height: 42)
                    .overlay {
                        if isCenterHovered {
                            RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.45))
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                        }
                    }
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .help("Show Full Player")
            .accessibilityLabel("Show Full Player")
            // Names in the middle, with the seek line along the bottom of the bar.
            VStack(spacing: 1) {
                Text(player.title).font(.callout.weight(.semibold))
                if !byline.isEmpty {
                    Text(byline).font(.caption).foregroundStyle(.primary.opacity(0.75))
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: isCenterHovered ? -5 : -2)
            .overlay(alignment: .bottom) { SeekBar(style: isCenterHovered ? .inline : .line) }
            TrackMenu()
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onHover { hovering in withAnimation(.smooth(duration: 0.2)) { isCenterHovered = hovering } }
    }
}

/// Where the playing track can lead.
private struct TrackMenu: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            PageLinks(album: player.albumLink, artists: player.artistLinks)
            Divider()
            Button("Show Full Player") { navigation.showsPlayer = true }
        }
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

private struct ClickShield: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Color.clear.contentShape(.capsule)
    }
}
