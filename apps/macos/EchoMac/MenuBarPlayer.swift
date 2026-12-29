import SwiftUI

/// The small player behind the menu bar icon.
struct MenuBarPlayer: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            if player.hasMedia {
                HStack(spacing: 12) {
                    ArtworkView(image: player.artwork, cornerRadius: 8).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.title).font(.headline).lineLimit(2)
                        if !player.artist.isEmpty { Text(player.artist).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                SeekBar()
                HStack(spacing: 4) {
                    ShuffleButton(isCompact: true)
                    TransportControls(isCompact: true)
                    RepeatButton(isCompact: true)
                }
                VolumeSlider()
            } else {
                ContentUnavailableView("Not Playing", systemImage: "music.note").frame(height: 120)
            }
            Divider()
            HStack {
                Button("Open SwiftEcho") {
                    openWindow(id: EchoMacApp.mainWindow)
                    NSApp.activate()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 290)
    }
}
