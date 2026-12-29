import EchoKit
import SwiftUI

enum SettingsTab: Hashable {
    case general, playback, library, extensions
}

struct SettingsView: View {
    @Environment(NavigationModel.self) private var navigation

    var body: some View {
        @Bindable var navigation = navigation
        TabView(selection: $navigation.settingsTab) {
            GeneralSettings()
                .frame(height: 340)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            PlaybackSettings()
                .frame(height: 560)
                .tabItem { Label("Playback", systemImage: "play.circle") }
                .tag(SettingsTab.playback)
            LibrarySettings()
                .frame(height: 340)
                .tabItem { Label("Library", systemImage: "music.note.house") }
                .tag(SettingsTab.library)
            ExtensionsView()
                .frame(height: 560)
                .tabItem { Label("Extensions", systemImage: "puzzlepiece.extension") }
                .tag(SettingsTab.extensions)
        }
        .frame(width: 740)
        .showsExtensionMessages(at: .bottom)
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppPreference.appearance) private var appearance = Appearance.system
    @AppStorage(AppPreference.showsMenuBarPlayer) private var showsMenuBarPlayer = true
    @AppStorage(AppPreference.checksForUpdates) private var checksForUpdates = true

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .onChange(of: appearance) { appearance.apply() }
            PlayerStylePicker()
            Toggle(isOn: $showsMenuBarPlayer) {
                Text("Show SwiftEcho in the menu bar")
                Text("Music keeps playing when you close the window.")
            }
            Toggle(isOn: $checksForUpdates) {
                Text("Check for new versions")
                Text("Asks GitHub once a day.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct PlaybackSettings: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let settings = player.settings
        if let state = settings.state {
            Form {
                Section {
                    OptionPicker("Streaming Quality", options: settings.engine.streamQualities, selection: state.streamQuality) {
                        settings.engine.setStreamQuality(id: $0)
                    }
                    if !state.outputs.isEmpty {
                        Picker("Sound Output", selection: Binding(
                            get: { state.outputId }, set: { settings.engine.setOutput(id: $0) }
                        )) {
                            Text("System Default").tag(String?.none)
                            ForEach(state.outputs, id: \.id) { Text($0.title).tag(String?.some($0.id)) }
                        }
                    }
                    CommittingSlider(
                        "Crossfade", summary: "Blends the end of a song into the next one.",
                        value: Int(state.fadeSeconds), in: 0...10
                    ) { $0 == 0 ? "Off" : "\($0) s" } onCommit: { settings.engine.setFadeSeconds(seconds: Int32($0)) }
                }
                Section {
                    Toggle(isOn: Binding(
                        get: { state.keepsQueue }, set: { settings.engine.setKeepsQueue(enabled: $0) }
                    )) {
                        Text("Remember the queue")
                        Text("Brings it back when you open SwiftEcho again.")
                    }
                    Toggle(isOn: Binding(
                        get: { state.startsRadio }, set: { settings.engine.setStartsRadio(enabled: $0) }
                    )) {
                        Text("Continue with similar songs")
                        Text("Adds them to the queue after you play a single song. Not every extension can.")
                    }
                }
                Section("Volume Levelling") {
                    OptionPicker("Level by", options: settings.engine.replayGainModes, selection: state.replayGainMode) {
                        settings.engine.setReplayGainMode(id: $0)
                    }
                    Group {
                        CommittingSlider(
                            "Extra Volume", summary: "For songs with loudness information.",
                            value: Int(state.preampDb), in: -12...12, label: Self.decibels
                        ) { settings.engine.setPreampDb(db: Int32($0)) }
                        CommittingSlider(
                            "Extra Volume Without Information", summary: "For all other songs.",
                            value: Int(state.untaggedPreampDb), in: -12...12, label: Self.decibels
                        ) { settings.engine.setUntaggedPreampDb(db: Int32($0)) }
                        Toggle(isOn: Binding(
                            get: { state.preventsClipping }, set: { settings.engine.setPreventsClipping(enabled: $0) }
                        )) {
                            Text("Prevent distortion")
                            Text("Turns a song down when levelling would make it too loud.")
                        }
                    }
                    .disabled(state.replayGainMode == "Off")
                }
            }
            .formStyle(.grouped)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private static func decibels(_ value: Int) -> String { value > 0 ? "+\(value) dB" : "\(value) dB" }
}

private struct LibrarySettings: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @State private var isChoosing = false
    @State private var removed: EchoMusicFolder?

    var body: some View {
        let library = player.musicFolders
        Form {
            Section {
                ForEach(library?.folders ?? [], id: \.id) { folder in
                    HStack {
                        Image(systemName: "folder.fill").foregroundStyle(.tint)
                        VStack(alignment: .leading) {
                            Text(folder.name)
                            Text((folder.path as NSString).abbreviatingWithTildeInPath)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("Show in Finder", systemImage: "magnifyingglass") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder.path)])
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Show in Finder")
                        Button("Remove \(folder.name)", systemImage: "minus.circle") { removed = folder }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Remove from Library")
                    }
                }
                if library?.folders.isEmpty != false {
                    Text("No folders yet.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Music Folders")
            } footer: {
                HStack {
                    if let library, library.isScanning {
                        ProgressView().controlSize(.small)
                        Text("Reading \(library.scannedFiles) of \(library.totalFiles) files…").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Add Folder…") { isChoosing = true }
                }
            }
            if let local = player.sources.first(where: \.isLocalLibrary) {
                LabeledContent("Scanning and Artwork") {
                    Button("Options…") {
                        player.extensions.selection = local.id
                        navigation.settingsTab = .extensions
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { player.addMusicFolder(url) }
        }
        .confirmationDialog(
            "Remove “\(removed?.name ?? "")” from your library?",
            isPresented: Binding(get: { removed != nil }, set: { if !$0 { removed = nil } }),
            presenting: removed
        ) { folder in
            Button("Remove", role: .destructive) { player.removeMusicFolder(folder) }
        } message: { _ in
            Text("The music files stay where they are.")
        }
    }
}

/// A menu that explains the current choice underneath.
struct OptionPicker: View {
    let title: String
    let summary: String?
    let options: [EchoOption]
    let selection: String
    let onSelect: (String) -> Void

    init(
        _ title: String, summary: String? = nil, options: [EchoOption], selection: String,
        onSelect: @escaping (String) -> Void
    ) {
        self.title = title
        self.summary = summary
        self.options = options
        self.selection = selection
        self.onSelect = onSelect
    }

    var body: some View {
        Picker(selection: Binding(get: { selection }, set: onSelect)) {
            ForEach(options, id: \.id) { Text($0.title).tag($0.id) }
        } label: {
            Text(title)
            if let text = summary ?? options.first(where: { $0.id == selection })?.summary { Text(text) }
        }
    }
}

/// Reports whole numbers, and only once the drag ends.
struct CommittingSlider: View {
    let title: String
    let summary: String?
    let value: Int
    let range: ClosedRange<Int>
    let step: Int
    let label: (Int) -> String
    let onCommit: (Int) -> Void
    @State private var dragged: Double?

    init(
        _ title: String, summary: String? = nil, value: Int, in range: ClosedRange<Int>, step: Int = 1,
        label: @escaping (Int) -> String = { "\($0)" }, onCommit: @escaping (Int) -> Void
    ) {
        self.title = title
        self.summary = summary
        self.value = value
        self.range = range
        self.step = step
        self.label = label
        self.onCommit = onCommit
    }

    var body: some View {
        let shown = dragged ?? Double(value)
        LabeledContent {
            HStack {
                Slider(
                    value: Binding(get: { shown }, set: { newValue in
                        // Without a drag, as from the keyboard, nothing announces the end.
                        if dragged == nil { onCommit(rounded(newValue)) } else { dragged = newValue }
                    }),
                    in: Double(range.lowerBound)...Double(max(range.upperBound, range.lowerBound + 1))
                ) {
                    Text(title)
                } onEditingChanged: { isEditing in
                    if isEditing {
                        dragged = Double(value)
                    } else if let last = dragged {
                        dragged = nil
                        onCommit(rounded(last))
                    }
                }
                .labelsHidden()
                .frame(width: 180)
                Text(label(rounded(shown))).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            }
        } label: {
            Text(title)
            if let summary { Text(summary) }
        }
    }

    private func rounded(_ value: Double) -> Int {
        let steps = ((value - Double(range.lowerBound)) / Double(step)).rounded()
        return min(range.lowerBound + Int(steps) * step, range.upperBound)
    }
}
