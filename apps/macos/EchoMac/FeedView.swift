import EchoKit
import SwiftUI

/// Home, Library and the pages opened from them.
struct FeedView: View {
    let feed: FeedModel
    let title: String
    /// Main screens can switch between extensions. Opened pages belong to one.
    var showsSources = false
    @Environment(PlayerModel.self) private var player

    private var showsLocalLibrary: Bool {
        showsSources && player.sources.contains { $0.isSelected && $0.isLocalLibrary }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let state = feed.state, state.tabs.count > 1 {
                TabStrip(feed: feed, state: state)
                Divider()
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(title)
        .toolbar {
            if showsSources { SourcePicker() }
            ToolbarItem {
                Button("Refresh", systemImage: "arrow.clockwise") { feed.refresh() }
                    .help("Refresh")
                    .disabled(feed.state?.isRefreshing ?? true)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let state = feed.state {
            if state.rows.isEmpty, state.errorTitle == nil, showsLocalLibrary, let folders = player.musicFolders,
               !folders.hasFolders || folders.isScanning {
                MusicFolderPrompt(folders: folders)
            } else if !state.rows.isEmpty || state.canFilter {
                FeedList(feed: feed, state: state)
            } else if let error = state.errorTitle {
                ContentUnavailableView {
                    Label("Couldn’t Load \(title)", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { feed.retry() }
                }
            } else if let emptyTitle = state.emptyTitle {
                ContentUnavailableView(
                    emptyTitle,
                    systemImage: "music.note.list",
                    description: state.emptyMessage.map(Text.init)
                )
            } else {
                ProgressView()
            }
        } else {
            ProgressView()
        }
    }
}

/// Stands in for the offline extension's Compose banner, which SwiftUI can't show.
private struct MusicFolderPrompt: View {
    @Environment(PlayerModel.self) private var player
    let folders: EchoMusicFolders

    var body: some View {
        if folders.isScanning {
            VStack(spacing: 12) {
                ProgressView()
                Text("Scanning your music…")
                if folders.totalFiles > 0 {
                    Text("\(folders.scannedFiles) of \(folders.totalFiles) files")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            ContentUnavailableView {
                Label("No Music Folder", systemImage: "folder.badge.plus")
            } description: {
                Text("Choose a folder and Echo will add the music inside it.")
            } actions: {
                Button("Add Music Folder…") { player.isChoosingFolder = true }
            }
        }
    }
}

private struct SourcePicker: ToolbarContent {
    @Environment(PlayerModel.self) private var player

    var body: some ToolbarContent {
        @Bindable var player = player
        ToolbarItem {
            if player.sources.count > 1 {
                Picker("Extension", selection: $player.selectedSource) {
                    ForEach(player.sources, id: \.id) { Text($0.name).tag($0.id) }
                }
                .help("Choose which extension to browse")
            }
        }
    }
}

private struct TabStrip: View {
    let feed: FeedModel
    let state: EchoFeedState

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(state.tabs, id: \.id) { tab in
                    let isSelected = tab.id == state.selectedTabId
                    Button(tab.title) { feed.selectTab(tab.id) }
                        .buttonStyle(.plain)
                        .fontWeight(isSelected ? .semibold : .regular)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.quinary), in: .capsule)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
    }
}

private struct FeedList: View {
    let feed: FeedModel
    let state: EchoFeedState

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if state.canPlayAll || state.canFilter {
                    FeedControls(feed: feed, state: state)
                }
                ForEach(state.rows, id: \.id) { FeedRowView(feed: feed, row: $0) }
                footer
            }
            .padding(.vertical, 16)
        }
        .id(state.selectedTabId)
    }

    @ViewBuilder private var footer: some View {
        if let notice = state.noticeTitle {
            HStack {
                Label(notice, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                Button("Try Again") { feed.retryNotice() }
            }
            .frame(maxWidth: .infinity)
            .padding()
        } else if state.canLoadMore || state.isAppending || state.isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .padding()
                // Runs again after each page, in case the new rows leave this on screen.
                .task(id: state.rows.reduce(0) { $0 + $1.cards.count }) { feed.loadMore() }
        } else if let emptyTitle = state.emptyTitle {
            Text(emptyTitle)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(40)
        } else if let error = state.errorTitle {
            Text(error)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(40)
        }
    }
}

private struct FeedControls: View {
    let feed: FeedModel
    let state: EchoFeedState

    var body: some View {
        HStack {
            if state.canPlayAll {
                Button("Play", systemImage: "play.fill") { feed.playAll(shuffle: false) }
                    .buttonStyle(.borderedProminent)
                Button("Shuffle", systemImage: "shuffle") { feed.playAll(shuffle: true) }
            }
            Spacer()
            if state.canFilter {
                TextField("Filter", text: Binding(get: { state.filterText }, set: { feed.setFilterText($0) }))
                    .onSubmit { feed.submitFilter() }
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}
