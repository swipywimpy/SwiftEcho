import SwiftUI

/// The full player.
struct NowPlayingView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: 20) {
            ArtworkView(image: player.artwork)
                .frame(maxWidth: 420, maxHeight: 420)
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            VStack(spacing: 4) {
                Text(player.title)
                    .font(.title2.weight(.semibold))
                if !player.artist.isEmpty {
                    Text(player.artist).foregroundStyle(.secondary)
                }
                if !player.album.isEmpty {
                    Text(player.album).font(.callout).foregroundStyle(.tertiary)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            SeekBar().frame(maxWidth: 420)
            TransportControls()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    var cornerRadius = 12.0

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: "music.note")
                                .resizable()
                                .scaledToFit()
                                .padding(cornerRadius)
                                .frame(maxWidth: 88)
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityLabel("Artwork")
    }
}

struct SeekBar: View {
    @Environment(PlayerModel.self) private var player
    /// Puts the times beside the slider instead of under it.
    var isCompact = false
    /// Set while dragging, so engine updates do not move the thumb under the pointer.
    @State private var scrubMs: Double?

    private var position: Double { min(scrubMs ?? player.positionMs, player.durationMs) }

    var body: some View {
        Group {
            if isCompact {
                HStack(spacing: 8) {
                    elapsed
                    slider
                    total
                }
            } else {
                VStack(spacing: 2) {
                    slider
                    HStack {
                        elapsed
                        Spacer()
                        total
                    }
                }
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private var elapsed: some View { Text(formatted(position)).fixedSize() }
    private var total: some View { Text(formatted(player.durationMs)).fixedSize() }

    private var slider: some View {
        Slider(
            value: Binding(get: { position }, set: { scrubMs = $0 }),
            in: 0...max(player.durationMs, 1)
        ) { editing in
            if !editing, let target = scrubMs {
                player.seek(toMs: target)
                scrubMs = nil
            }
        }
        .controlSize(.small)
        .disabled(player.durationMs <= 0)
        .accessibilityLabel("Position")
    }

    private func formatted(_ milliseconds: Double) -> String {
        let duration = Duration.milliseconds(Int64(milliseconds))
        return duration >= .seconds(3600)
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}

struct TransportControls: View {
    @Environment(PlayerModel.self) private var player
    var isCompact = false

    var body: some View {
        HStack(spacing: isCompact ? 14 : 32) {
            Button("Previous", systemImage: "backward.fill") { player.previous() }
                .font(isCompact ? .body : .title2)
                .disabled(!player.canGoPrevious)
            Button(
                player.isPlaying ? "Pause" : "Play",
                systemImage: player.isPlaying ? "pause.circle.fill" : "play.circle.fill"
            ) { player.togglePlayPause() }
                .font(.system(size: isCompact ? 30 : 48))
                .overlay {
                    if player.isLoading {
                        ProgressView()
                            .controlSize(isCompact ? .mini : .small)
                            .offset(y: isCompact ? 22 : 38)
                    }
                }
            Button("Next", systemImage: "forward.fill") { player.next() }
                .font(isCompact ? .body : .title2)
                .disabled(!player.canGoNext)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }
}
