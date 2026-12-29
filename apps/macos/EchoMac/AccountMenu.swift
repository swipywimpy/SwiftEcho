import EchoKit
import SwiftUI

/// Accounts of every extension that has them, for the menu bar and SwiftEcho's icon in it.
struct AccountMenu: View {
    @Environment(\.openSettings) private var openSettings
    let player: PlayerModel
    let navigation: NavigationModel

    private var model: ExtensionsModel { player.extensions }
    private var extensions: [EchoExtensionInfo] {
        model.installed.filter { $0.isEnabled && (!$0.accounts.isEmpty || !$0.loginMethods.isEmpty) }
    }

    var body: some View {
        if extensions.count == 1, let item = extensions.first {
            Section(item.name) { content(item) }
        } else if extensions.isEmpty {
            Text("No Extensions With Accounts")
            Button("Show Extensions in Settings…") { showSettings(nil) }
        } else {
            ForEach(extensions, id: \.id) { item in
                Menu(item.name) { content(item) }
            }
        }
    }

    @ViewBuilder private func content(_ item: EchoExtensionInfo) -> some View {
        let isBusy = model.busy.contains(item.id) || item.isUpdating || !item.isLoaded
        Group {
            if !item.accounts.isEmpty {
                Picker("Account", selection: Binding(
                    get: { item.accountId },
                    set: { account in
                        guard account != item.accountId else { return }
                        perform(item) { model.engine.selectAccount(id: item.id, accountId: account, onFinished: $0) }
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
                Button(loginTitle(item, method)) { logIn(item, method) }
            }
            ForEach(item.accounts, id: \.id) { account in
                Button("Log Out of “\(account.name)”") {
                    perform(item) { model.engine.signOut(id: item.id, accountId: account.id, onFinished: $0) }
                }
            }
        }
        .disabled(isBusy)
        Divider()
        Button("Show in Settings…") { showSettings(item) }
    }

    private func loginTitle(_ item: EchoExtensionInfo, _ method: EchoLoginMethod) -> LocalizedStringKey {
        // Only worth naming when there is a choice.
        if item.loginMethods.count > 1 {
            return item.accounts.isEmpty ? "Log In (\(method.title))…" : "Add Account (\(method.title))…"
        }
        return item.accounts.isEmpty ? "Log In…" : "Add Account…"
    }

    private func logIn(_ item: EchoExtensionInfo, _ method: EchoLoginMethod) {
        if method.kind == .web {
            NSApp.activate()
            perform(item) { model.engine.signInOnWeb(id: item.id, methodId: method.id, onFinished: $0) }
        } else {
            // Settings has the form.
            model.requestedLogin = .init(extensionId: item.id, methodId: method.id)
            showSettings(item)
        }
    }

    /// Settings also shows what went wrong.
    private func perform(_ item: EchoExtensionInfo, _ action: (@escaping (String?) -> Void) -> Void) {
        model.perform(item.id, onFailure: { showSettings(item) }, action)
    }

    private func showSettings(_ item: EchoExtensionInfo?) {
        if let item { model.selection = item.id }
        navigation.settingsTab = .extensions
        openSettings()
        NSApp.activate()
    }
}
