import EchoKit
import SwiftUI

/// Fills in for something that did not load. Asks to sign in when that is all it takes.
struct LoadErrorView: View {
    @Environment(PlayerModel.self) private var player
    let title: LocalizedStringKey
    let error: String
    /// The extension that wants an account, if that is what went wrong.
    let signInExtensionId: String?
    let retry: () -> Void

    var body: some View {
        if let item = player.extensions.installed.first(where: { $0.id == signInExtensionId }) {
            ContentUnavailableView {
                Label("\(item.name) Sign-In Required", systemImage: "person.crop.circle")
            } description: {
                Text("Sign in to your \(item.name) account to see this.")
            } actions: {
                HStack(spacing: 10) {
                    SignInButton(item: item)
                    Button("Try Again", action: retry).glassButton()
                }
            }
        } else {
            ContentUnavailableView {
                Label(title, systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again", action: retry).glassButton()
            }
        }
    }
}

private struct SignInButton: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.openSettings) private var openSettings
    let item: EchoExtensionInfo

    var body: some View {
        let actions = AccountActions(player: player, navigation: navigation, openSettings: openSettings)
        Group {
            if item.accountId == nil, !item.accounts.isEmpty {
                // Already signed in, but browsing without an account.
                Menu("Sign In") {
                    ForEach(item.accounts, id: \.id) { account in
                        Button("Use “\(account.name)”") { actions.use(account.id, of: item) }
                    }
                    Divider()
                    ForEach(item.loginMethods, id: \.id) { method in
                        Button("Add Account (\(method.title))…") { actions.logIn(item, method) }
                    }
                }
                .menuStyle(.button)
                .fixedSize()
            } else {
                Button("Sign In") {
                    // Extensions list the usual way first.
                    if let method = item.loginMethods.first {
                        actions.logIn(item, method)
                    } else {
                        actions.showSettings(item)
                    }
                }
            }
        }
        .glassButton(isProminent: true)
        .disabled(actions.isBusy(item))
    }
}
