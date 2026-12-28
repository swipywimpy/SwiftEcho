import EchoKit
import SwiftUI

/// The full player, over a blurred copy of the artwork.
struct NowPlayingView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: 22) {
            ArtworkView(image: player.artwork)
                .frame(maxWidth: 440, maxHeight: 440)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                .scaleEffect(player.isPlaying ? 1 : 0.92)
                .animation(.spring(duration: 0.45, bounce: 0.25), value: player.isPlaying)
            VStack(spacing: 4) {
                Text(player.title).font(.title2.bold())
                if !subtitle.isEmpty {
                    Text(subtitle).font(.title3).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            SeekBar().frame(maxWidth: 440)
            HStack(spacing: 34) {
                ShuffleButton()
                TransportControls()
                RepeatButton()
            }
            .padding(.horizontal, 30)
            .frame(height: 72)
            .glass(in: .capsule)
            VolumeSlider().frame(maxWidth: 260)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backdrop }
        .environment(\.colorScheme, .dark)
        .navigationTitle("Now Playing")
        .hidesToolbarTitle()
        .toolbarBackground(.hidden, for: .windowToolbar)
    }

    private var subtitle: String {
        [player.artist, player.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    private var backdrop: some View {
        Color(white: 0.12)
            .overlay {
                if let artwork = player.artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 80, opaque: true)
                        .saturation(1.3)
                }
            }
            .overlay(.black.opacity(0.45))
            .clipped()
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.6), value: player.artwork)
            .accessibilityHidden(true)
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
    /// Leaves out the times, which show in a tooltip instead.
    var isCompact = false
    /// Set while dragging, so engine updates do not move the bar under the pointer.
    @State private var scrubMs: Double?

    private var position: Double { min(scrubMs ?? player.positionMs, player.durationMs) }

    var body: some View {
        VStack(spacing: 4) {
            LineSlider(
                value: player.durationMs > 0 ? position / player.durationMs : 0,
                label: "Position",
                height: isCompact ? 3 : 6
            ) { fraction, isFinal in
                let target = fraction * player.durationMs
                scrubMs = isFinal ? nil : target
                if isFinal { player.seek(toMs: target) }
            }
            .disabled(player.durationMs <= 0)
            .help(isCompact ? "\(formatted(position)) of \(formatted(player.durationMs))" : "")
            if !isCompact {
                HStack {
                    Text(formatted(position))
                    Spacer()
                    Text("-" + formatted(player.durationMs - position))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private func formatted(_ milliseconds: Double) -> String {
        let duration = Duration.milliseconds(Int64(milliseconds))
        return duration >= .seconds(3600)
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}

struct VolumeSlider: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
            LineSlider(value: player.volume, label: "Volume", height: 4) { volume, _ in player.setVolume(volume) }
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// A thin bar without a thumb that thickens under the pointer. Takes and reports fractions from 0 to 1.
private struct LineSlider: View {
    let value: Double
    let label: LocalizedStringKey
    let height: Double
    let onChange: (_ value: Double, _ isFinal: Bool) -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        let isActive = isHovered || isDragging
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.18))
                Capsule().fill(.primary.opacity(isActive ? 0.9 : 0.6)).frame(width: width * min(max(value, 0), 1))
            }
            .frame(height: isActive ? height + 3 : height)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        onChange(min(max(drag.location.x / width, 0), 1), false)
                    }
                    .onEnded { drag in
                        isDragging = false
                        onChange(min(max(drag.location.x / width, 0), 1), true)
                    }
            )
        }
        .frame(height: height + 7)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isActive)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { onChange($0, true) }), in: 0...1) { Text(label) }
        }
    }
}

struct ShuffleButton: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Button("Shuffle", systemImage: "shuffle") { player.toggleShuffle() }
            .modifier(ModeButtonStyle(isOn: player.isShuffled))
    }
}

struct RepeatButton: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Button("Repeat", systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") { player.cycleRepeatMode() }
            .modifier(ModeButtonStyle(isOn: player.repeatMode != .off))
            .accessibilityValue(player.repeatMode == .one ? "One" : player.repeatMode == .all ? "All" : "Off")
    }
}

private struct ModeButtonStyle: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .foregroundStyle(.primary.opacity(isOn ? 1 : 0.6))
            .padding(5)
            // A highlight rather than the accent colour, which can vanish against the artwork behind the glass.
            .background(.primary.opacity(isOn ? 0.2 : 0), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct TransportControls: View {
    @Environment(PlayerModel.self) private var player
    var isCompact = false

    var body: some View {
        HStack(spacing: isCompact ? 14 : 30) {
            Button("Previous", systemImage: "backward.fill") { player.previous() }
                .font(isCompact ? .title3 : .title)
                .disabled(!player.canGoPrevious)
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                player.togglePlayPause()
            }
            .font(.system(size: isCompact ? 22 : 36))
            .contentTransition(.symbolEffect(.replace))
            .opacity(player.isLoading ? 0 : 1)
            .overlay { if player.isLoading { ProgressView().controlSize(.small) } }
            // Keeps its neighbours still when the symbol changes.
            .frame(width: isCompact ? 24 : 40)
            Button("Next", systemImage: "forward.fill") { player.next() }
                .font(isCompact ? .title3 : .title)
                .disabled(!player.canGoNext)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }
}
