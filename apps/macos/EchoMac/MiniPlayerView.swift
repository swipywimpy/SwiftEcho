import SwiftUI

extension View {
    /// Each page needs its own bar: in a split view, an opened page covers anything around the stack.
    func miniPlayerBar() -> some View { modifier(MiniPlayerBar()) }
}

private struct MiniPlayerBar: ViewModifier {
    @Environment(PlayerModel.self) private var player

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if player.hasMedia { MiniPlayerView() }
        }
    }
}

/// Floats over every page, which scrolls behind it. Its artwork and title open the full player.
struct MiniPlayerView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsVolume: true).frame(minWidth: 640, maxWidth: 820)
            bar(showsVolume: false)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private func bar(showsVolume: Bool) -> some View {
        HStack(spacing: 18) {
            HStack(spacing: 14) {
                ShuffleButton()
                TransportControls(isCompact: true)
                RepeatButton()
            }
            nowPlaying.frame(maxWidth: .infinity)
            if showsVolume { VolumeSlider().frame(width: 110) }
        }
        .padding(.leading, 20)
        .padding(.trailing, showsVolume ? 20 : 12)
        .frame(height: 58)
        .glass(in: .capsule)
        // Stops clicks between the controls from reaching the page behind the glass.
        .background { Button("") {}.buttonStyle(ClickShield()).accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
    }

    private var nowPlaying: some View {
        HStack(spacing: 10) {
            Button { navigation.showsPlayer = true } label: {
                ArtworkView(image: player.artwork, cornerRadius: 6).frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .help("Show Full Player")
            .accessibilityLabel("Show Full Player")
            VStack(alignment: .leading, spacing: 3) {
                Button { navigation.showsPlayer = true } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(player.title).font(.callout.weight(.semibold))
                        if !player.artist.isEmpty {
                            Text(player.artist).font(.caption).foregroundStyle(.primary.opacity(0.75))
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                SeekBar(isCompact: true)
            }
        }
    }
}

private struct ClickShield: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Color.clear.contentShape(.capsule)
    }
}
