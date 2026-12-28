import SwiftUI

/// The bar under every screen. Its artwork and title open the full player.
struct MiniPlayerView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 16) {
                Button { player.isExpanded = true } label: {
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
