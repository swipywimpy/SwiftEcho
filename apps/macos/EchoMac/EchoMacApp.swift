import AppKit
import SwiftUI

@main
struct EchoMacApp: App {
    static let mainWindow = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(AppPreference.showsMenuBarPlayer) private var showsMenuBarPlayer = true

    var body: some Scene {
        Window("SwiftEcho", id: Self.mainWindow) {
            RootView()
                .environment(delegate.player)
                .environment(delegate.navigation)
        }
        .defaultSize(width: 1180, height: 760)
        .commands { PlayerCommands(updates: delegate.updates, player: delegate.player, navigation: delegate.navigation) }
        Settings {
            SettingsView()
                .environment(delegate.player)
                .environment(delegate.navigation)
        }
        MenuBarExtra("SwiftEcho", image: "MenuBarIcon", isInserted: $showsMenuBarPlayer) {
            MenuBarMenu(player: delegate.player, navigation: delegate.navigation)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let player = PlayerModel()
    let updates = UpdateChecker()
    private(set) lazy var navigation = NavigationModel(player: player)

    func applicationWillFinishLaunching(_ notification: Notification) { AppPreference.registerDefaults() }

    /// Unlike `onOpenURL`, this gets files opened together in one call, so they form one queue.
    func application(_ application: NSApplication, open urls: [URL]) {
        player.open(urls)
    }

    /// Menu shortcuts run before text fields see a key, so give Space and ⌘ with an arrow back while typing.
    func applicationDidFinishLaunching(_ notification: Notification) {
        Appearance.saved.apply()
        Task { await updates.checkDaily() }
        // An open sheet, such as the one for adding an extension, would otherwise keep the app from quitting.
        NotificationCenter.default.addObserver(
            forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main
        ) { notification in
            let window = notification.object as? NSWindow
            DispatchQueue.main.async {
                window?.sheets.forEach { $0.preventsApplicationTerminationWhenModal = false }
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let isPlaybackKey = switch event.specialKey {
            case .leftArrow, .rightArrow, .upArrow, .downArrow: modifiers == .command
            default: modifiers.isEmpty && event.charactersIgnoringModifiers == " "
            }
            guard isPlaybackKey, let text = event.window?.firstResponder as? NSTextView else { return event }
            text.keyDown(with: event)
            return nil
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        player.setAppInForeground(true)
    }

    func applicationDidHide(_ notification: Notification) {
        player.setAppInForeground(false)
    }

    /// With SwiftEcho in the menu bar, there is still something to come back to.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: AppPreference.showsMenuBarPlayer)
    }

    /// The engine saves the playback position and stops its helper processes before we quit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        player.shutdown { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

/// A view, because only views can open Settings.
private struct LookupButton: View {
    @Environment(\.openSettings) private var openSettings
    let player: PlayerModel
    let navigation: NavigationModel
    let title: LocalizedStringKey
    let kind: ExtensionsModel.Lookup.Kind

    var body: some View {
        Button(title) {
            navigation.settingsTab = .extensions
            player.extensions.lookup = .init(kind: kind, isInSettings: true)
            openSettings()
        }
    }
}

struct PlayerCommands: Commands {
    let updates: UpdateChecker
    let player: PlayerModel
    let navigation: NavigationModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About SwiftEcho") {
                // The empty build number keeps "(1)" from following the version.
                NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: AppBuild.version, .version: ""])
                NSApp.activate()
            }
        }
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { Task { await updates.check() } }
        }
        CommandGroup(replacing: .newItem) {
            Button("Open Audio…") { player.isChoosingFiles = true }
                .keyboardShortcut("o")
            Button("Add Music Folder…") { player.isChoosingFolder = true }
            Button("Add Extension…") { player.isChoosingExtension = true }
            LookupButton(player: player, navigation: navigation, title: "Add Extension From Link…", kind: .link)
            LookupButton(player: player, navigation: navigation, title: "Add Extension From Shortcode…", kind: .shortcode)
        }
        CommandGroup(after: .textEditing) {
            Button("Search") { navigation.startSearch() }.keyboardShortcut("f")
        }
        CommandGroup(before: .sidebar) {
            Button("Refresh") { navigation.refresh() }
                .keyboardShortcut("r")
                .disabled(!navigation.canRefresh)
            Picker("Extension", selection: Bindable(player).selectedSource) {
                ForEach(player.sources, id: \.id) { Text($0.name).tag($0.id) }
            }
            Divider()
        }
        CommandMenu("Account") { AccountMenu(player: player, navigation: navigation) }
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
            Toggle("Shuffle", isOn: Binding(get: { player.isShuffled }, set: { _ in player.toggleShuffle() }))
                .disabled(!player.hasMedia)
            Button("Change Repeat Mode") { player.cycleRepeatMode() }
                .disabled(!player.hasMedia)
            Divider()
            Button("Increase Volume") { player.setVolume(player.volume + 0.1) }
                .keyboardShortcut(.upArrow)
            Button("Decrease Volume") { player.setVolume(player.volume - 0.1) }
                .keyboardShortcut(.downArrow)
            Divider()
            Button(navigation.panel == .lyrics ? "Hide Lyrics" : "Show Lyrics") { navigation.toggle(.lyrics) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!player.hasMedia)
            Button(navigation.panel == .queue ? "Hide Queue" : "Show Queue") { navigation.toggle(.queue) }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(!player.hasMedia)
            Button(navigation.showsPlayer ? "Hide Full Player" : "Show Full Player") {
                navigation.showsPlayer.toggle()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!player.hasMedia)
        }
    }
}
