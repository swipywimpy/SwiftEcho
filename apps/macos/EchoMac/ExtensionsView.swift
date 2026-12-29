import EchoKit
import SwiftUI
import UniformTypeIdentifiers

/// The Extensions page: a list, and everything about the selected one beside it.
struct ExtensionsView: View {
    @Environment(PlayerModel.self) private var player
    @State private var isChoosingFile = false

    private var model: ExtensionsModel { player.extensions }

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                list
                Divider()
                footer
            }
            .frame(width: 230)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { selectFirst() }
        .onChange(of: model.installed.map(\.id)) { selectFirst() }
        .fileImporter(
            isPresented: $isChoosingFile,
            allowedContentTypes: [UTType(filenameExtension: PlayerModel.extensionSuffix) ?? .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { urls.forEach(player.addExtension) }
        }
        .showsExtensionLookup(inSettings: true)
        .alert("Extension Error", isPresented: Binding(
            get: { model.error != nil && model.lookup == nil }, set: { if !$0 { model.error = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.error ?? "")
        }
    }

    private func selectFirst() {
        let ids = model.installed.map(\.id) + model.available.map(\.packageId)
        if model.selection.map(ids.contains) != true { model.selection = model.installed.first?.id }
    }

    private var list: some View {
        List(selection: Bindable(model).selection) {
            Section("Installed") {
                ForEach(model.installed, id: \.id) { item in
                    HStack(spacing: 10) {
                        ExtensionIcon(data: item.icon, size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.name).lineLimit(1)
                            Text(item.isEnabled ? item.role : "Off").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if item.error != nil {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                                .accessibilityLabel("Has a problem")
                        } else if item.newVersion != nil {
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint)
                                .accessibilityLabel("Update available")
                        }
                    }
                    .opacity(item.isEnabled ? 1 : 0.6)
                    .padding(.vertical, 2)
                }
            }
            if !model.available.isEmpty {
                Section("From Your Stores") {
                    ForEach(model.available, id: \.packageId) { item in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.name).lineLimit(1)
                            Text(item.storeName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private var footer: some View {
        HStack {
            Menu("Add Extension", systemImage: "plus") {
                AddExtensionButtons(isInSettings: true) { isChoosingFile = true }
                if !model.stores.isEmpty {
                    Divider()
                    Menu("Remove Store") {
                        ForEach(model.stores, id: \.url) { store in
                            Button(store.name.isEmpty ? store.url : store.name) { model.engine.removeStore(url: store.url) }
                        }
                    }
                }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .fixedSize()
            .help("Add Extension")
            Spacer()
            if model.isCheckingUpdates || player.pendingExtensions > 0 {
                ProgressView().controlSize(.small)
            } else {
                Button("Check for Updates") { model.perform("updates") { model.engine.checkForUpdates(onFinished: $0) } }
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    @ViewBuilder private var detail: some View {
        if let item = model.installed.first(where: { $0.id == model.selection }) {
            ExtensionDetail(item: item).id(item.id)
        } else if let item = model.available.first(where: { $0.packageId == model.selection }) {
            AvailableDetail(item: item)
        } else {
            ContentUnavailableView("No Extension Selected", systemImage: "puzzlepiece.extension")
        }
    }
}

struct ExtensionIcon: View {
    let data: Data?
    let size: Double

    var body: some View {
        Group {
            if let image = data.flatMap(NSImage.init(data:)) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: size * 0.22).fill(.quaternary).overlay {
                    Image(systemName: "puzzlepiece.extension.fill").font(.system(size: size * 0.45)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .accessibilityHidden(true)
    }
}

private struct AvailableDetail: View {
    @Environment(PlayerModel.self) private var player
    let item: EchoAvailableExtension

    var body: some View {
        let model = player.extensions
        ContentUnavailableView {
            Label(item.name, systemImage: "puzzlepiece.extension")
        } description: {
            Text(item.summary)
            Text("Version \(item.version) from \(item.storeName)")
        } actions: {
            if item.isInstalling || model.busy.contains(item.packageId) {
                ProgressView()
            } else {
                Button("Install") {
                    model.perform(item.packageId) { model.engine.installAvailable(packageId: item.packageId, onFinished: $0) }
                }
                .glassButton(isProminent: true)
            }
        }
    }
}

private struct ExtensionDetail: View {
    @Environment(PlayerModel.self) private var player
    let item: EchoExtensionInfo
    @State private var isRemoving = false
    @State private var login: EchoLoginMethod?

    private var model: ExtensionsModel { player.extensions }
    private var isBusy: Bool { model.busy.contains(item.id) || item.isUpdating }

    var body: some View {
        Form {
            Section {
                header
                if item.canDisable {
                    Toggle("Use This Extension", isOn: Binding(
                        get: { item.isEnabled },
                        set: { isOn in
                            model.perform(item.id) { model.engine.setEnabled(id: item.id, enabled: isOn, onFinished: $0) }
                        }
                    ))
                    .disabled(isBusy)
                }
            }
            if let error = item.error {
                Section {
                    LabeledContent {
                        Button("Try Again") { model.perform(item.id) { model.engine.reload(id: item.id, onFinished: $0) } }
                            .disabled(isBusy)
                    } label: {
                        Label("This extension could not start.", systemImage: "exclamationmark.triangle.fill")
                        Text(error)
                    }
                }
            }
            if let version = item.newVersion {
                LabeledContent("Version \(version) is available") {
                    Button("Update") {
                        model.perform(item.id) { model.engine.update(packageId: item.packageId, onFinished: $0) }
                    }
                    .disabled(isBusy)
                }
            }
            if !item.accounts.isEmpty || !item.loginMethods.isEmpty { accounts }
            ForEach(Array(item.settings.enumerated()), id: \.offset) { _, section in
                Section {
                    ForEach(section.items, id: \.key) { SettingRow(extensionId: item.id, setting: $0) }
                } header: {
                    Text(section.title)
                    if let summary = section.summary { Text(summary) }
                }
            }
            .disabled(!item.isLoaded)
            if item.canRemove {
                Section {
                    Button("Remove Extension…", role: .destructive) { isRemoving = true }.disabled(isBusy)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove “\(item.name)”?", isPresented: $isRemoving) {
            Button("Remove", role: .destructive) { model.remove(item) }
        } message: {
            Text("You can add it again later.")
        }
        .sheet(item: $login) { LoginSheet(item: item, method: $0) }
        .onChange(of: model.requestedLogin, initial: true) { _, request in
            guard let request, request.extensionId == item.id else { return }
            model.requestedLogin = nil
            if let method = item.loginMethods.first(where: { $0.id == request.methodId }) { start(method) }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ExtensionIcon(data: item.icon, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.title2.bold())
                Text("\(item.role) · Version \(item.version) · \(item.origin)").foregroundStyle(.secondary)
                if !item.summary.isEmpty { Text(item.summary).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            if isBusy || item.isLoading { ProgressView().controlSize(.small) }
        }
    }

    private var accounts: some View {
        Section("Account") {
            ForEach(item.accounts, id: \.rowID) { account in
                HStack {
                    ArtworkImage(uri: account.avatarUri, headers: account.avatarHeaders, symbol: "person.fill", maxPixels: 64)
                        .frame(width: 30, height: 30)
                        .clipShape(.circle)
                    VStack(alignment: .leading) {
                        Text(account.name)
                        if let subtitle = account.subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if account.id == item.accountId {
                        Text("In Use").foregroundStyle(.secondary)
                    } else {
                        Button("Use") {
                            model.perform(item.id) { model.engine.selectAccount(id: item.id, accountId: account.id, onFinished: $0) }
                        }
                    }
                    Button("Log Out") {
                        model.perform(item.id) { model.engine.signOut(id: item.id, accountId: account.id, onFinished: $0) }
                    }
                }
            }
            if item.accountId != nil {
                Button("Browse Without an Account") {
                    model.perform(item.id) { model.engine.selectAccount(id: item.id, accountId: nil, onFinished: $0) }
                }
            }
            ForEach(item.loginMethods, id: \.rowID) { method in
                LabeledContent(method.title) {
                    Button(item.accounts.isEmpty ? "Log In…" : "Add Account…") { start(method) }
                }
            }
            .disabled(!item.isLoaded)
        }
        .disabled(isBusy)
    }

    private func start(_ method: EchoLoginMethod) {
        guard method.kind == .web else { return login = method }
        model.perform(item.id) { model.engine.signInOnWeb(id: item.id, methodId: method.id, onFinished: $0) }
    }
}

extension EchoLoginMethod: @retroactive Identifiable {}

// Extensions pick these IDs, so an account and a sign-in method in one list can share theirs.
private extension EchoAccount { var rowID: String { "account/\(id)" } }
private extension EchoLoginMethod { var rowID: String { "method/\(id)" } }

private struct LoginSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let item: EchoExtensionInfo
    let method: EchoLoginMethod
    @State private var values: [String: String] = [:]
    @State private var callback = ""
    @State private var error: String?
    @State private var isSending = false

    private var isComplete: Bool {
        method.kind == .oauth
            ? !callback.isEmpty
            : method.fields.allSatisfy { !$0.isRequired || !(values[$0.id] ?? "").isEmpty }
    }

    var body: some View {
        Form {
            Section {
                if method.kind == .oauth {
                    LabeledContent {
                        Button("Open Browser") {
                            if let url = method.pageUrl.flatMap(URL.init), url.scheme == "https" || url.scheme == "http" {
                                openURL(url)
                            }
                        }
                    } label: {
                        Text("Log in in your browser")
                        Text("Then copy the address of the page you end up on.")
                    }
                    TextField("Address", text: $callback)
                }
                ForEach(method.fields, id: \.id) { field in
                    let value = Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 })
                    if field.isSecret {
                        SecureField(field.title, text: value, prompt: field.hint.map(Text.init))
                    } else {
                        TextField(field.title, text: value, prompt: field.hint.map(Text.init), axis: field.isMultiline ? .vertical : .horizontal)
                            .lineLimit(field.isMultiline ? 3...6 : 1...1)
                    }
                }
            } header: {
                Text("Log In to \(item.name)")
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .disabled(isSending)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            for field in method.fields where !field.initialValue.isEmpty { values[field.id] = field.initialValue }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Log In", action: send).disabled(!isComplete || isSending)
            }
        }
    }

    private func send() {
        let engine = player.extensions.engine
        isSending = true
        error = nil
        let finish: (String?) -> Void = { message in
            isSending = false
            if let message { error = message } else { dismiss() }
        }
        if method.kind == .oauth {
            engine.signInWithOAuth(
                id: item.id, methodId: method.id,
                callbackUrl: callback.trimmingCharacters(in: .whitespacesAndNewlines), onFinished: finish
            )
        } else {
            engine.signInWithForm(id: item.id, methodId: method.id, values: values, onFinished: finish)
        }
    }
}

/// One setting an extension declares.
private struct SettingRow: View {
    @Environment(PlayerModel.self) private var player
    let extensionId: String
    let setting: EchoSetting

    private var model: ExtensionsModel { player.extensions }
    private var key: String { "\(extensionId)/\(setting.key)" }

    var body: some View {
        switch setting.kind {
        case .switch_:
            Toggle(isOn: Binding(get: { setting.isOn }, set: { isOn in
                save { model.engine.setSwitch(id: extensionId, key: setting.key, value: isOn, onFinished: $0) }
            })) { label }
        case .text:
            SettingField(setting: setting) { text in
                save { model.engine.setText(id: extensionId, key: setting.key, value: text, onFinished: $0) }
            } label: { label }
        case .slider:
            CommittingSlider(
                setting.title, summary: setting.summary, value: Int(setting.number),
                in: Int(setting.min)...Int(setting.max), step: Int(setting.step)
            ) { number in
                save { model.engine.setNumber(id: extensionId, key: setting.key, value: Int32(number), onFinished: $0) }
            }
        case .choice:
            OptionPicker(setting.title, summary: setting.summary, options: setting.options, selection: setting.text) { id in
                save { model.engine.setText(id: extensionId, key: setting.key, value: id, onFinished: $0) }
            }
        case .multichoice:
            LabeledContent {
                Menu(setting.selected.isEmpty ? "None" : "\(setting.selected.count) selected") {
                    ForEach(setting.options, id: \.id) { option in
                        Toggle(option.title, isOn: Binding(get: { setting.selected.contains(option.id) }, set: { isOn in
                            let rest = setting.selected.filter { $0 != option.id }
                            save {
                                model.engine.setSelected(
                                    id: extensionId, key: setting.key,
                                    values: isOn ? rest + [option.id] : rest, onFinished: $0
                                )
                            }
                        }))
                    }
                }
                .fixedSize()
            } label: { label }
        default:
            LabeledContent {
                if model.busy.contains(key) {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Run") { save { model.engine.runAction(id: extensionId, key: setting.key, onFinished: $0) } }
                        .accessibilityLabel(setting.title)
                }
            } label: { label }
        }
    }

    @ViewBuilder private var label: some View {
        Text(setting.title)
        if let summary = setting.summary { Text(summary) }
    }

    private func save(_ action: (@escaping (String?) -> Void) -> Void) { model.perform(key, action) }
}

/// Saves on Return, or when the field is left.
private struct SettingField<Label: View>: View {
    let setting: EchoSetting
    let onCommit: (String) -> Void
    @ViewBuilder let label: Label
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        LabeledContent {
            Group {
                if setting.isSecret {
                    SecureField(setting.title, text: $text, prompt: setting.hint.map(Text.init))
                } else {
                    TextField(setting.title, text: $text, prompt: setting.hint.map(Text.init))
                }
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(width: 190)
            .focused($isFocused)
            .onSubmit(commit)
        } label: { label }
        .onAppear { text = setting.text }
        .onChange(of: setting.text) { text = setting.text }
        .onChange(of: isFocused) { if !isFocused { commit() } }
    }

    private func commit() { if text != setting.text { onCommit(text) } }
}

/// Finds what is behind a link, then installs what is picked.
/// The ways to add an extension, for the menus in the sidebar and in Settings.
struct AddExtensionButtons: View {
    @Environment(PlayerModel.self) private var player
    let isInSettings: Bool
    let chooseFile: () -> Void

    var body: some View {
        Button("From a File…", systemImage: "doc", action: chooseFile)
        Button("From a Link…", systemImage: "link") {
            player.extensions.lookup = .init(kind: .link, isInSettings: isInSettings)
        }
        Button("From a Shortcode…", systemImage: "number") {
            player.extensions.lookup = .init(kind: .shortcode, isInSettings: isInSettings)
        }
    }
}

extension View {
    func showsExtensionLookup(inSettings: Bool) -> some View { modifier(ExtensionLookup(isInSettings: inSettings)) }
}

private struct ExtensionLookup: ViewModifier {
    @Environment(PlayerModel.self) private var player
    let isInSettings: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { player.extensions.lookup.flatMap { $0.isInSettings == isInSettings ? $0 : nil } },
            set: { player.extensions.lookup = $0 }
        )) { AddLinkSheet(kind: $0.kind) }
    }
}

private struct AddLinkSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    let kind: ExtensionsModel.Lookup.Kind
    @State private var link = ""
    @State private var found: EchoFoundExtensions?
    @State private var picked: Set<Int32> = []
    @State private var savesStore = true
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        Form {
            if let found {
                Section {
                    ForEach(found.items, id: \.index) { item in
                        Toggle(isOn: Binding(
                            get: { picked.contains(item.index) },
                            set: { if $0 { picked.insert(item.index) } else { picked.remove(item.index) } }
                        )) {
                            Text(item.name)
                            Text(item.isUpdate ? "Update to version \(item.version)"
                                : item.isInstalled ? "Version \(item.version), already installed" : "Version \(item.version)")
                            if !item.summary.isEmpty { Text(item.summary) }
                        }
                    }
                    if found.storeName != nil { Toggle("Keep this store to see its other extensions", isOn: $savesStore) }
                } header: {
                    Text(found.storeName ?? (kind == .link ? "Found at This Link" : "Found With This Shortcode"))
                } footer: {
                    status(or: "Only add extensions from people you trust.")
                }
            } else {
                Section {
                    TextField(
                        kind == .link ? "Link" : "Shortcode", text: $link,
                        prompt: Text(kind == .link ? "https://" : "abc123")
                    )
                    .autocorrectionDisabled()
                    .onSubmit(find)
                } header: {
                    Text(kind == .link ? "Add an Extension From a Link" : "Add an Extension From a Shortcode")
                } footer: {
                    status(or: kind == .link
                        ? "A link to an extension file, its GitHub page or an extension store."
                        : "A short code like abc123, or a GitHub project written as owner/repo.")
                }
            }
        }
        .formStyle(.grouped)
        .disabled(isWorking)
        .frame(width: 460)
        .frame(maxHeight: 480)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isWorking && found != nil) }
            ToolbarItem(placement: .confirmationAction) {
                if let found {
                    Button(picked.isEmpty && found.storeName != nil ? "Save Store" : "Install") { install(found) }
                        .disabled(isWorking || (picked.isEmpty && (found.storeName == nil || !savesStore)))
                } else {
                    Button("Continue", action: find).disabled(isWorking || trimmedLink.isEmpty)
                }
            }
        }
    }

    @ViewBuilder private func status(or hint: String) -> some View {
        if isWorking {
            ProgressView().controlSize(.small)
        } else if let error {
            Text(error).foregroundStyle(.red)
        } else {
            Text(hint).foregroundStyle(.secondary)
        }
    }

    private var trimmedLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func find() {
        guard !isWorking, !trimmedLink.isEmpty else { return }
        isWorking = true
        error = nil
        player.extensions.engine.find(link: trimmedLink) { result, message in
            isWorking = false
            // What the shortener answers for codes it does not know.
            let isUnknownCode = kind == .shortcode && message?.hasSuffix("(HTTP 404)") == true
            error = isUnknownCode ? "Nothing was found with this shortcode. Check it for typos." : message
            found = result
            guard let items = result?.items else { return }
            // A long store starts with only the updates picked.
            picked = Set(items.filter { $0.isUpdate || (!$0.isInstalled && items.count <= 3) }.map(\.index))
        }
    }

    private func install(_ found: EchoFoundExtensions) {
        isWorking = true
        error = nil
        player.extensions.engine.install(
            found: found, indices: picked.sorted().map { KotlinInt(int: $0) },
            savesStore: savesStore && found.storeName != nil
        ) { message in
            isWorking = false
            if let message { error = message } else { dismiss() }
        }
    }
}
