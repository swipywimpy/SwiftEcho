import Collaboration
import EchoKit
import SwiftUI

/// Who is listening: the account signed in to the extension being browsed, or else the Mac's own user.
struct AccountRow: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let source = player.extensions.installed.first { $0.id == player.selectedSource }
        let account = source?.accounts.first { $0.id == source?.accountId }
        Button {
            player.extensions.selection = player.selectedSource
            navigation.settingsTab = .extensions
            openSettings()
        } label: {
            HStack(spacing: 10) {
                picture(account)
                    .frame(width: 30, height: 30)
                    .clipShape(.circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account?.name ?? MacUser.name).lineLimit(1)
                    if let commit = AppBuild.commit {
                        Text("Version \(commit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(account == nil ? "Your Mac account" : "Signed in to \(source?.name ?? "this extension")")
    }

    @ViewBuilder
    private func picture(_ account: EchoAccount?) -> some View {
        if account == nil, let picture = MacUser.picture {
            Image(nsImage: picture).resizable().scaledToFill()
        } else {
            ArtworkImage(
                uri: account?.avatarUri, headers: account?.avatarHeaders ?? [:], symbol: "person.fill", maxPixels: 90
            )
        }
    }
}

/// Read from this Mac, and only shown in the window.
@MainActor
private enum MacUser {
    static let name = NSFullUserName().isEmpty ? NSUserName() : NSFullUserName()
    static let picture = CBIdentity(name: NSUserName(), authority: .local())?.image
}

private enum AppBuild {
    /// Written by build-framework.sh. Ends in "+" when the build has changes that aren't committed.
    static let commit: String? = Bundle.main.url(forResource: "commit", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .flatMap { $0.isEmpty ? nil : $0 }
}
