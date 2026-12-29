import EchoKit
import SwiftUI

/// Accounts of every extension that has them, for the menu bar and SwiftEcho's icon in it.
struct AccountMenu: View {
    @Environment(\.openSettings) private var openSettings
    let player: PlayerModel
    let navigation: NavigationModel

    private var actions: AccountActions {
        AccountActions(player: player, navigation: navigation, openSettings: openSettings)
    }
    private var extensions: [EchoExtensionInfo] {
        player.extensions.installed.filter { $0.isEnabled && (!$0.accounts.isEmpty || !$0.loginMethods.isEmpty) }
    }

    var body: some View {
        if extensions.count == 1, let item = extensions.first {
            Section(item.name) { content(item) }
        } else if extensions.isEmpty {
            Text("No Extensions With Accounts")
            Button("Show Extensions in Settings…") { actions.showSettings(nil) }
        } else {
            ForEach(extensions, id: \.id) { item in
                Menu(item.name) { content(item) }
            }
        }
    }

    @ViewBuilder private func content(_ item: EchoExtensionInfo) -> some View {
        Group {
            if !item.accounts.isEmpty {
                Picker("Account", selection: Binding(
                    get: { item.accountId },
                    set: { account in
                        guard account != item.accountId else { return }
                        actions.use(account, of: item)
                    }
                )) {
                    ForEach(item.accounts, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                    Text("Browse Without an Account").tag(String?.none)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
            }
            ForEach(item.loginMethods, id: \.id) { method in
                Button(loginTitle(item, method)) { actions.logIn(item, method) }
            }
            ForEach(item.accounts, id: \.id) { account in
                Button("Log Out of “\(account.name)”") { actions.logOut(account, of: item) }
            }
        }
        .disabled(actions.isBusy(item))
        Divider()
        Button("Show in Settings…") { actions.showSettings(item) }
    }

    private func loginTitle(_ item: EchoExtensionInfo, _ method: EchoLoginMethod) -> LocalizedStringKey {
        // Only worth naming when there is a choice.
        if item.loginMethods.count > 1 {
            return item.accounts.isEmpty ? "Log In (\(method.title))…" : "Add Account (\(method.title))…"
        }
        return item.accounts.isEmpty ? "Log In…" : "Add Account…"
    }
}

/// What the account menu and sign-in messages have in common.
@MainActor
struct AccountActions {
    let player: PlayerModel
    let navigation: NavigationModel
    let openSettings: OpenSettingsAction

    private var model: ExtensionsModel { player.extensions }

    func isBusy(_ item: EchoExtensionInfo) -> Bool {
        model.busy.contains(item.id) || item.isUpdating || !item.isLoaded
    }

    /// Nil browses without an account.
    func use(_ accountId: String?, of item: EchoExtensionInfo) {
        perform(item) { model.engine.selectAccount(id: item.id, accountId: accountId, onFinished: $0) }
    }

    func logOut(_ account: EchoAccount, of item: EchoExtensionInfo) {
        perform(item) { model.engine.signOut(id: item.id, accountId: account.id, onFinished: $0) }
    }

    func logIn(_ item: EchoExtensionInfo, _ method: EchoLoginMethod) {
        if method.kind == .web {
            NSApp.activate()
            perform(item) { model.engine.signInOnWeb(id: item.id, methodId: method.id, onFinished: $0) }
        } else {
            // Settings has the form.
            model.requestedLogin = .init(extensionId: item.id, methodId: method.id)
            showSettings(item)
        }
    }

    func showSettings(_ item: EchoExtensionInfo?) {
        if let item { model.selection = item.id }
        navigation.settingsTab = .extensions
        openSettings()
        NSApp.activate()
    }

    /// Settings also shows what went wrong.
    private func perform(_ item: EchoExtensionInfo, _ action: (@escaping (String?) -> Void) -> Void) {
        model.perform(item.id, onFailure: { showSettings(item) }, action)
    }
}
