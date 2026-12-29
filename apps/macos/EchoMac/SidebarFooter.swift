import EchoKit
import SwiftUI

/// Sits at the foot of the sidebar, where Music keeps the account.
struct SidebarFooter: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            SourcePicker()
            if let commit = AppBuild.commit {
                Text("Version \(commit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Divider() }
    }
}

/// The extension being browsed and who is signed in to it. Clicking it lists the extensions.
private struct SourcePicker: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var player = player
        let source = player.extensions.installed.first { $0.id == player.selectedSource }
        let account = source?.accounts.first { $0.id == source?.accountId }
        let name = player.pendingExtensions > 0
            ? "Adding…" : player.sources.first(where: \.isSelected)?.name ?? "Extensions"
        Menu {
            Picker("Extension", selection: $player.selectedSource) {
                ForEach(player.sources, id: \.id) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Add Extension…", systemImage: "plus") { player.isChoosingExtension = true }
            Button("Manage Extensions…", systemImage: "gearshape") {
                player.extensions.selection = player.selectedSource
                navigation.settingsTab = .extensions
                openSettings()
            }
        } label: {
            HStack(spacing: 10) {
                if let account {
                    ArtworkImage(
                        uri: account.avatarUri, headers: account.avatarHeaders, symbol: "person.fill", maxPixels: 90
                    )
                    .frame(width: 30, height: 30)
                    .clipShape(.circle)
                } else {
                    ExtensionIcon(data: source?.icon, size: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    if let account {
                        Text(account.name).lineLimit(1)
                        Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text(name).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .help("Choose which extension to browse")
    }
}

enum AppBuild {
    /// The bundle's own version number is that of the Echo release it is based on.
    static var version: String {
        let echo = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return [commit, "Based on Echo \(echo)"].compactMap(\.self).joined(separator: "\n")
    }

    /// Written by build-framework.sh. Ends in "+" when the build has changes that aren't committed.
    static let commit: String? = Bundle.main.url(forResource: "commit", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .flatMap { $0.isEmpty ? nil : $0 }
}
