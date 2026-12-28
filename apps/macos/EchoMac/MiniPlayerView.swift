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

/// The bar under every screen. Its artwork and title open the full player.
struct MiniPlayerView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 16) {
                Button { navigation.showsPlayer = true } label: {
                    HStack(spacing: 10) {
                        ArtworkView(image: player.artwork, cornerRadius: 6)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(player.title).fontWeight(.medium)
                            if !player.artist.isEmpty {
                                Text(player.artist).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Show Full Player")
                .accessibilityLabel("Show Full Player")
                .accessibilityValue("\(player.title), \(player.artist)")
                .frame(minWidth: 180, maxWidth: 260)

                SeekBar(isCompact: true)
                    .frame(maxWidth: .infinity)

                TransportControls(isCompact: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }
}
