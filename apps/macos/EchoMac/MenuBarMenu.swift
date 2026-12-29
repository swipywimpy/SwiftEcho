import SwiftUI

/// The menu behind the menu bar icon.
struct MenuBarMenu: View {
    @Environment(\.openWindow) private var openWindow
    let player: PlayerModel
    let navigation: NavigationModel

    var body: some View {
        Button("Show SwiftEcho") {
            openWindow(id: EchoMacApp.mainWindow)
            NSApp.activate()
        }
        Divider()
        Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }.disabled(!player.hasMedia)
        Button("Next") { player.next() }.disabled(!player.canGoNext)
        Button("Previous") { player.previous() }.disabled(!player.canGoPrevious)
        Divider()
        Menu("Account") { AccountMenu(player: player, navigation: navigation) }
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
    }
}
