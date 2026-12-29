import EchoKit
import SwiftUI

/// The full player, over a blurred copy of the artwork. A video takes the place of the cover.
struct NowPlayingView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        HStack(spacing: 24) {
            controls.frame(maxWidth: .infinity, maxHeight: .infinity)
            if let panel = navigation.panel {
                SidePanel(kind: panel)
                    // The accent colour can vanish against the artwork.
                    .tint(.white)
                    // Ends above the buttons in the corner.
                    .padding(.bottom, 24)
                    .frame(maxWidth: 640, maxHeight: .infinity)
                    // Starts at the middle of the window, like Music.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.4), value: navigation.panel)
        .animation(.smooth(duration: 0.4), value: player.video)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }

    private var controls: some View {
        VStack(spacing: 22) {
            if let video = player.video {
                VideoPane(video: video)
                    .frame(maxWidth: 960)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                    // Keeps clear of the buttons in the window's corners.
                    .padding(.top, 24)
                    .transition(.opacity)
            } else {
                ArtworkView(image: player.artwork)
                    .frame(maxWidth: 440, maxHeight: 440)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                    .scaleEffect(player.isPlaying ? 1 : 0.92)
                    .animation(.spring(duration: 0.45, bounce: 0.25), value: player.isPlaying)
                    .transition(.opacity)
            }
            VStack(spacing: 4) {
                Text(player.title).font(.title2.bold())
                if !player.artist.isEmpty { link(player.artist, to: player.artistLinks.first) }
                if !player.album.isEmpty { link(player.album, to: player.albumLink).opacity(0.8) }
            }
            .lineLimit(1)
            // Room for a button on each side.
            .padding(.horizontal, 42)
            .frame(maxWidth: 440)
            .overlay {
                HStack {
                    if player.canLike { LikeButton() }
                    Spacer()
                    TrackMenu()
                }
                .font(.system(size: 17))
            }
            // Sits nearer the bar than the artwork.
            .padding(.top, 10)
            .padding(.bottom, -8)
            SeekBar().frame(maxWidth: 440)
            VStack(spacing: 12) {
                HStack(spacing: 18) {
                    ShuffleButton()
                    TransportControls()
                    RepeatButton()
                }
                .padding(.horizontal, 24)
                .frame(height: 76)
                .clearGlass(in: .capsule)
                HStack(spacing: 8) {
                    if let quality = player.audioQuality { AudioQualityMenu(quality: quality) }
                    if let outputs = player.audioOutputs, !outputs.devices.isEmpty { AudioOutputMenu(outputs: outputs) }
                }
            }
        }
    }

    @ViewBuilder private func link(_ title: String, to page: EchoMediaLink?) -> some View {
        let text = Text(title).font(.title3).foregroundStyle(.secondary)
        if let page {
            Button { navigation.open(page) } label: { text }.buttonStyle(.plain)
        } else {
            text
        }
    }
}

/// Sits beside the window's own buttons.
struct HidePlayerButton: View {
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        Button("Hide Full Player", systemImage: "xmark") { navigation.showsPlayer = false }
            .labelStyle(.iconOnly)
            .font(.system(size: 14, weight: .semibold))
            .buttonStyle(Style())
            .keyboardShortcut(.cancelAction)
            .help("Hide Full Player")
            .padding(.leading, 92)
            .padding(.top, 9)
            .environment(\.colorScheme, .dark)
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .frame(width: 34, height: 34)
                .clearGlass(in: .circle)
                .contentShape(.circle)
        }
    }
}

/// Sits in the top corner, across from `HidePlayerButton`.
struct PlayerVolume: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 10) {
            LineSlider(
                value: player.volume, label: "Volume", height: 5, hitHeight: 34, fill: .white, hasThumb: true
            ) { volume, _ in
                player.setVolume(volume)
            }
            .frame(width: 116)
            Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: player.volume)
                .font(.system(size: 13))
                .frame(width: 22)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .clearGlass(in: .capsule)
        .help("Volume")
        .padding(.trailing, 10)
        .padding(.top, 9)
        .environment(\.colorScheme, .dark)
    }
}

/// Sits in the bottom corner.
struct PlayerPanelButtons: View {
    var body: some View {
        HStack(spacing: 4) {
            PanelButton(kind: .lyrics, lightsUp: true)
            PanelButton(kind: .queue, lightsUp: true)
        }
        .padding(.horizontal, 5)
        .frame(height: 38)
        .clearGlass(in: .capsule)
        .padding(10)
        .environment(\.colorScheme, .dark)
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

private struct LikeButton: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Button(player.isLiked ? "Unlike" : "Like", systemImage: player.isLiked ? "heart.fill" : "heart") {
            player.toggleLike()
        }
        .labelStyle(.iconOnly)
        .contentTransition(.symbolEffect(.replace))
        .buttonStyle(PlayerButtonStyle())
        .help(player.isLiked ? "Unlike" : "Like")
    }
}

/// Shows what the track plays at, and opens the other choices its source has.
private struct AudioQualityMenu: View {
    @Environment(PlayerModel.self) private var player
    let quality: EchoAudioQuality

    var body: some View {
        Menu {
            Section("Audio Quality") {
                if quality.canUseAuto {
                    choice("Auto", details: "Adjusts to network speed", isOn: quality.isAuto) {
                        player.selectAutoAudioQuality()
                    }
                }
                ForEach(quality.options, id: \.id) { option in
                    choice(option.title, details: option.details, isOn: option.isPlaying && !quality.isAuto) {
                        player.selectAudioQuality(option.id)
                    }
                }
            }
        } label: {
            Label(quality.label, systemImage: "waveform")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GlassPillButtonStyle())
        .fixedSize()
        .help("Audio Quality")
        .accessibilityLabel("Audio Quality, \(quality.label)")
    }

    private func choice(
        _ title: String, details: String?, isOn: Bool, select: @escaping () -> Void
    ) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in select() })) {
            Text(title)
            if let details { Text(details) }
        }
    }
}

/// Moves SwiftEcho's own sound, not the rest of the Mac's.
private struct AudioOutputMenu: View {
    @Environment(PlayerModel.self) private var player
    let outputs: EchoAudioOutputs

    var body: some View {
        Menu {
            Section("Audio Output") {
                choice("System Default", id: nil)
                ForEach(outputs.devices, id: \.id) { choice($0.title, id: $0.id) }
            }
        } label: {
            Label("Audio Output", systemImage: "headphones").labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GlassPillButtonStyle())
        .fixedSize()
        .help("Audio Output")
        .accessibilityLabel("Audio Output")
    }

    private func choice(_ title: String, id: String?) -> some View {
        Toggle(title, isOn: Binding(get: { outputs.selectedId == id }, set: { _ in player.selectAudioOutput(id) }))
    }
}

private struct GlassPillButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium).monospacedDigit())
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(.primary.opacity(isHovered ? 0.12 : 0), in: .capsule)
            .clearGlass(in: .capsule)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

struct SeekBar: View {
    enum Style {
        /// The times sit under the bar.
        case full
        /// Only a thin line.
        case line
        /// A thick line, with the times above both ends.
        case scrubbing
    }

    @Environment(PlayerModel.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    var style = Style.full
    /// Whether the pointer is on the bar or dragging it.
    var isScrubbing = Binding.constant(false)
    /// Set while dragging, so engine updates do not move the bar under the pointer.
    @State private var scrubMs: Double?
    @State private var isHovered = false

    private var position: Double { min(scrubMs ?? player.positionMs, player.durationMs) }

    var body: some View {
        Group {
            if style == .full {
                VStack(spacing: 4) {
                    slider(height: 6)
                    HStack {
                        elapsed
                        Spacer()
                        remaining
                    }
                }
            } else {
                slider(height: style == .scrubbing ? 6 : 2)
                    .onHover {
                        isHovered = $0
                        updateScrubbing()
                    }
                    .overlay {
                        if style == .scrubbing {
                            HStack {
                                elapsed
                                Spacer()
                                remaining
                            }
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.primary)
                            .offset(y: -14)
                            .allowsHitTesting(false)
                        }
                    }
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.primary.opacity(0.7))
    }

    private var elapsed: some View { Text(formatted(position)).fixedSize() }
    private var remaining: some View { Text("-" + formatted(player.durationMs - position)).fixedSize() }

    private func slider(height: Double) -> some View {
        LineSlider(
            value: player.durationMs > 0 ? position / player.durationMs : 0,
            label: "Position",
            height: height,
            // The line sits in the middle. The larger area lifts it, and still reaches the foot of the mini player.
            hitHeight: style == .full ? nil : style == .scrubbing ? 26 : 14,
            fill: style == .full ? nil : colorScheme == .dark ? .white : .black
        ) { fraction, isFinal in
            let target = fraction * player.durationMs
            scrubMs = isFinal ? nil : target
            updateScrubbing()
            if isFinal { player.seek(toMs: target) }
        }
        .disabled(player.durationMs <= 0)
    }

    private func updateScrubbing() {
        isScrubbing.wrappedValue = player.durationMs > 0 && (isHovered || scrubMs != nil)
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

/// A thin bar that thickens under the pointer, or has a thumb. Takes and reports fractions from 0 to 1.
private struct LineSlider: View {
    let value: Double
    let label: LocalizedStringKey
    let height: Double
    var hitHeight: Double?
    /// For bars on glass, which dims the system's own colours.
    var fill: Color?
    var hasThumb = false
    let onChange: (_ value: Double, _ isFinal: Bool) -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    private static let thumb = CGSize(width: 20, height: 12)

    var body: some View {
        let isActive = isHovered || isDragging
        let thumbWidth = hasThumb ? Self.thumb.width : 0
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            // The thumb stays within the bar, so its middle travels a little less than the bar's length.
            let travel = max(width - thumbWidth, 1)
            let filled = travel * min(max(value, 0), 1)
            let fraction = { (x: Double) in min(max((x - thumbWidth / 2) / travel, 0), 1) }
            ZStack(alignment: .leading) {
                Capsule().fill(fill.map { AnyShapeStyle($0.opacity(0.3)) } ?? AnyShapeStyle(.primary.opacity(0.18)))
                FilledPart(width: filled + thumbWidth / 2, isRoundAtEnd: fill == nil)
                    .fill(fill.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary.opacity(isActive ? 0.9 : 0.6)))
            }
            .frame(height: isActive && !hasThumb ? height + 3 : height)
            .overlay(alignment: .leading) {
                if hasThumb {
                    Capsule()
                        .fill(.white)
                        .frame(width: Self.thumb.width, height: Self.thumb.height)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 0.5)
                        .scaleEffect(isDragging ? 1.15 : 1)
                        .offset(x: filled)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .overlay {
                DragArea { x, isFinal in
                    isDragging = !isFinal
                    onChange(fraction(x), isFinal)
                }
            }
        }
        .frame(height: hitHeight ?? height + 7)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isActive)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { onChange($0, true) }), in: 0...1) { Text(label) }
        }
    }
}

/// The start of a capsule, up to `width`. A shape of its own, as clipping to the capsule can leave its end square.
private struct FilledPart: Shape {
    let width: Double
    let isRoundAtEnd: Bool

    func path(in rect: CGRect) -> Path {
        let filled = CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        let radius = isRoundAtEnd ? min(rect.height, width) / 2 : 0
        return Capsule().path(in: rect).intersection(
            UnevenRoundedRectangle(bottomTrailingRadius: radius, topTrailingRadius: radius).path(in: filled)
        )
    }
}

/// Reports where the pointer is, from the press to the release, and keeps the window still meanwhile.
private struct DragArea: NSViewRepresentable {
    let onDrag: (_ x: Double, _ isFinal: Bool) -> Void

    func makeNSView(context: Context) -> Area { Area() }

    func updateNSView(_ view: Area, context: Context) {
        view.onDrag = onDrag
        view.isEnabled = context.environment.isEnabled
    }

    final class Area: NSView {
        var onDrag: ((Double, Bool) -> Void)?
        var isEnabled = true
        private var isPointerInside = false { didSet { holdWindow() } }
        private var isDragging = false { didSet { holdWindow() } }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// In the title bar, the system starts to move the window before the app hears of the press.
        private func holdWindow() { window?.isMovable = !isPointerInside && !isDragging }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            isPointerInside = false
            isDragging = false
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self
            ))
        }

        override func mouseEntered(with event: NSEvent) { isPointerInside = true }
        override func mouseExited(with event: NSEvent) { isPointerInside = false }

        override func mouseDown(with event: NSEvent) {
            isDragging = true
            report(event, isFinal: false)
        }

        override func mouseDragged(with event: NSEvent) { report(event, isFinal: false) }

        override func mouseUp(with event: NSEvent) {
            isDragging = false
            report(event, isFinal: true)
        }

        private func report(_ event: NSEvent, isFinal: Bool) {
            if isEnabled { onDrag?(convert(event.locationInWindow, from: nil).x, isFinal) }
        }
    }
}

struct ShuffleButton: View {
    @Environment(PlayerModel.self) private var player
    var isCompact = false

    var body: some View {
        Button("Shuffle", systemImage: "shuffle") { player.toggleShuffle() }
            .modifier(ModeButtonStyle(isOn: player.isShuffled, isCompact: isCompact))
    }
}

struct RepeatButton: View {
    @Environment(PlayerModel.self) private var player
    var isCompact = false

    var body: some View {
        Button("Repeat", systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") { player.cycleRepeatMode() }
            .modifier(ModeButtonStyle(isOn: player.repeatMode != .off, isCompact: isCompact))
            .accessibilityValue(player.repeatMode == .one ? "One" : player.repeatMode == .all ? "All" : "Off")
    }
}

private struct ModeButtonStyle: ViewModifier {
    let isOn: Bool
    let isCompact: Bool

    func body(content: Content) -> some View {
        content
            .labelStyle(.iconOnly)
            .font(.system(size: isCompact ? 11 : 13, weight: .semibold))
            .buttonStyle(PlayerButtonStyle(size: isCompact ? 26 : 30, isOn: isOn, isSecondary: true))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A round highlight under the pointer, and a squeeze on press.
struct PlayerButtonStyle: ButtonStyle {
    var size = 30.0
    /// A highlight rather than the accent colour, which can vanish against the artwork behind the glass.
    var isOn = false
    var isSecondary = false
    /// White, with a dark symbol.
    var isLit = false
    /// Gives the symbol the accent colour.
    var isTinted = false

    func makeBody(configuration: Configuration) -> some View {
        PlayerButton(configuration: configuration, style: self)
    }

    private struct PlayerButton: View {
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false
        let configuration: Configuration
        let style: PlayerButtonStyle

        var body: some View {
            configuration.label
                .foregroundStyle(
                    style.isLit
                        ? AnyShapeStyle(.black.opacity(0.75))
                        : style.isTinted ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(.primary.opacity(!isEnabled ? 0.3 : style.isSecondary && !style.isOn ? 0.5 : 1))
                )
                .frame(width: style.size, height: style.size)
                .background(
                    style.isLit
                        ? AnyShapeStyle(.white.opacity(isHovered ? 1 : 0.88))
                        // A grey circle would dull the colour on it.
                        : style.isTinted ? AnyShapeStyle(Color.accentColor.opacity(isHovered ? 0.28 : 0.2))
                        : AnyShapeStyle(.primary.opacity(style.isOn ? 0.22 : isHovered && isEnabled ? 0.12 : 0)),
                    in: .circle
                )
                .scaleEffect(configuration.isPressed ? 0.88 : 1)
                .contentShape(.circle)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.15), value: isHovered)
                .animation(.spring(duration: 0.25), value: configuration.isPressed)
        }
    }
}

struct TransportControls: View {
    @Environment(PlayerModel.self) private var player
    var isCompact = false

    var body: some View {
        HStack(spacing: isCompact ? 0 : 16) {
            Button("Previous", systemImage: "backward.fill") { player.previous() }
                .font(isCompact ? .system(size: 15) : .title)
                .buttonStyle(PlayerButtonStyle(size: isCompact ? 32 : 52))
                .disabled(!player.canGoPrevious)
            EchoPlayButton(
                isPlaying: player.isPlaying, isLoading: player.isLoading, colors: player.coverColors,
                size: isCompact ? 38 : 60
            ) {
                player.togglePlayPause()
            }
            .padding(.horizontal, isCompact ? 4 : 0)
            Button("Next", systemImage: "forward.fill") { player.next() }
                .font(isCompact ? .system(size: 15) : .title)
                .buttonStyle(PlayerButtonStyle(size: isCompact ? 32 : 52))
                .disabled(!player.canGoNext)
        }
        .labelStyle(.iconOnly)
    }
}
