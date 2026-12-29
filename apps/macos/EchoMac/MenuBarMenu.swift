import SwiftUI

/// The menu behind the menu bar icon.
struct MenuBarMenu: View {
    @Environment(\.openWindow) private var openWindow
    let player: PlayerModel

    var body: some View {
        Button("Show SwiftEcho") {
            openWindow(id: EchoMacApp.mainWindow)
            NSApp.activate()
        }
        Divider()
        Button("Next") { player.next() }.disabled(!player.canGoNext)
        Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }.disabled(!player.hasMedia)
        Button("Previous") { player.previous() }.disabled(!player.canGoPrevious)
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
    }
}
