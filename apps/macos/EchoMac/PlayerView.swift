import SwiftUI
import UniformTypeIdentifiers

struct PlayerView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        @Bindable var player = player
        Group {
            if player.hasMedia {
                NowPlayingView()
            } else {
                ContentUnavailableView {
                    Label("Nothing Playing", systemImage: "music.note")
                } description: {
                    Text("Open an audio file, or drop one here.")
                } actions: {
                    Button("Open Audio…") { player.isChoosingFiles = true }
                }
            }
        }
        .frame(minWidth: 320, minHeight: 480)
        .dropDestination(for: URL.self) { urls, _ in
            player.open(urls)
            return !urls.isEmpty
        }
        .fileImporter(
            isPresented: $player.isChoosingFiles,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { player.open(urls) }
        }
        .alert(
            player.error?.header ?? "",
            isPresented: Binding(
                get: { player.error != nil },
                set: { if !$0 { player.dismissError() } }
            ),
            presenting: player.error
        ) { _ in
            Button("OK") { player.dismissError() }
        } message: { error in
            Text(error.message)
        }
    }
}

private struct NowPlayingView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: 20) {
            ArtworkView(image: player.artwork)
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
            SeekBar()
            TransportControls()
        }
        .padding(28)
    }
}

private struct ArtworkView: View {
    let image: NSImage?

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
                                .font(.system(size: 64))
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .accessibilityLabel("Artwork")
    }
}

private struct SeekBar: View {
    @Environment(PlayerModel.self) private var player
    /// Set while dragging, so engine updates do not move the thumb under the pointer.
    @State private var scrubMs: Double?

    private var position: Double { min(scrubMs ?? player.positionMs, player.durationMs) }

    var body: some View {
        VStack(spacing: 2) {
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
            HStack {
                Text(formatted(position))
                Spacer()
                Text(formatted(player.durationMs))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func formatted(_ milliseconds: Double) -> String {
        let duration = Duration.milliseconds(Int64(milliseconds))
        return duration >= .seconds(3600)
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}

private struct TransportControls: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 32) {
            Button("Previous", systemImage: "backward.fill") { player.previous() }
                .font(.title2)
                .disabled(!player.canGoPrevious)
            Button(
                player.isPlaying ? "Pause" : "Play",
                systemImage: player.isPlaying ? "pause.circle.fill" : "play.circle.fill"
            ) { player.togglePlayPause() }
                .font(.system(size: 48))
                .overlay {
                    if player.isLoading {
                        ProgressView().controlSize(.small).offset(y: 38)
                    }
                }
            Button("Next", systemImage: "forward.fill") { player.next() }
                .font(.title2)
                .disabled(!player.canGoNext)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }
}
