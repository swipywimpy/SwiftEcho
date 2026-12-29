import SwiftUI

/// What the full player is painted on, in the style chosen in Settings. A video stands in for the cover.
struct PlayerBackdrop: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage(AppPreference.playerStyle) private var style = PlayerStyle.standard

    private var colors: CoverColors { player.videoColors ?? player.coverColors ?? player.plainColors }

    var body: some View {
        ZStack {
            switch style {
            case .swirl: swirl
            case .blur: blur
            case .colorful: colors.background
            case .surface: Self.surface
            case .shader: FluidBackground(motion: player.fluid, colors: colors.fluid)
            }
        }
        .clipped()
        .animation(.easeInOut(duration: 0.6), value: player.artwork)
        .animation(.easeInOut(duration: 0.6), value: player.video)
        .animation(.easeInOut(duration: player.videoColors == nil ? 0.6 : 1.5), value: colors)
        .task(id: VideoColorsID(video: player.video, style: style)) {
            if style == .colorful || style == .shader { await player.followVideoColors() }
        }
        .accessibilityHidden(true)
    }

    static let surface = Color(white: 0.12)

    private var swirl: some View {
        Self.surface
            .overlay {
                if let video = player.video {
                    VideoSwirlBackground(video: video)
                } else if let artwork = player.artwork {
                    SwirlBackground(picture: artwork)
                }
            }
    }

    private var blur: some View {
        Self.surface
            .overlay {
                if let video = player.video {
                    VideoPicture(player: video.player, gravity: .resizeAspectFill)
                        .blur(radius: 80, opaque: true)
                        .saturation(1.3)
                } else if let artwork = player.artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 80, opaque: true)
                        .saturation(1.3)
                }
            }
            .overlay(.black.opacity(0.45))
    }
}

private struct VideoColorsID: Equatable {
    let video: PlayerModel.Video?
    let style: PlayerStyle
}

/// One small player for each style, in the app's orange.
struct PlayerStylePicker: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage(AppPreference.playerStyle) private var style = PlayerStyle.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Player Style")
            HStack(spacing: 12) {
                ForEach(PlayerStyle.allCases, id: \.self) { option in
                    let isSelected = option == style
                    Button { style = option } label: {
                        VStack(spacing: 6) {
                            preview(option)
                                .frame(height: 76)
                                .frame(maxWidth: .infinity)
                                .clipShape(.rect(cornerRadius: 10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(
                                            isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator),
                                            lineWidth: isSelected ? 3 : 1
                                        )
                                }
                            Text(option.title)
                                .font(.callout)
                                .fontWeight(isSelected ? .semibold : .regular)
                                .foregroundStyle(isSelected ? .primary : .secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }

    private static let sampleCover = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { bounds in
        NSGradient(colors: [.systemOrange, NSColor(red: 0.35, green: 0.12, blue: 0.02, alpha: 1)])?.draw(in: bounds, angle: -50)
        NSColor(red: 1, green: 0.75, blue: 0.35, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 34, y: 6, width: 26, height: 26)).fill()
        return true
    }

    private func preview(_ option: PlayerStyle) -> some View {
        let colors = player.plainColors
        return ZStack {
            switch option {
            case .swirl:
                SwirlBackground(picture: Self.sampleCover, isMoving: false)
            case .blur:
                // Stands in for a blurred cover.
                LinearGradient(colors: [.orange, Color(red: 0.45, green: 0.2, blue: 0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        Circle().fill(.orange).frame(width: 60).offset(x: -35, y: -20).blur(radius: 22)
                    }
                Color.black.opacity(0.45)
            case .colorful: colors.background
            case .surface: PlayerBackdrop.surface
            case .shader: FluidBackground(motion: nil, colors: colors.fluid)
            }
            Image("MenuBarIcon").renderingMode(.template).resizable().scaledToFit()
                .frame(width: 30)
                .foregroundStyle(colors.dark)
        }
        .environment(\.colorScheme, .dark)
    }
}
