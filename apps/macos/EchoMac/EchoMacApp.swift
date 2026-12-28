import AppKit
import SwiftUI

@main
struct EchoMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Echo", id: "main") {
            RootView()
                .environment(delegate.player)
        }
        .defaultSize(width: 960, height: 640)
        .commands { PlayerCommands(player: delegate.player) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let player = PlayerModel()

    /// Unlike `onOpenURL`, this gets files opened together in one call, so they form one queue.
    func application(_ application: NSApplication, open urls: [URL]) {
        player.open(urls)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        player.setAppInForeground(true)
    }

    func applicationDidHide(_ notification: Notification) {
        player.setAppInForeground(false)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// The engine saves the playback position and stops its helper processes before we quit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        player.shutdown { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

struct PlayerCommands: Commands {
    let player: PlayerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Audio…") { player.isChoosingFiles = true }
                .keyboardShortcut("o")
        }
        CommandMenu("Playback") {
            Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!player.hasMedia)
            Divider()
            Button("Next") { player.next() }
                .keyboardShortcut(.rightArrow)
                .disabled(!player.canGoNext)
            Button("Previous") { player.previous() }
                .keyboardShortcut(.leftArrow)
                .disabled(!player.canGoPrevious)
            Divider()
            Button(player.isExpanded ? "Hide Full Player" : "Show Full Player") {
                player.isExpanded.toggle()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!player.hasMedia)
        }
    }
}
