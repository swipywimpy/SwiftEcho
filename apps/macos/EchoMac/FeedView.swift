import EchoKit
import SwiftUI

/// Home, Library and the pages opened from them.
struct FeedView: View {
    @Environment(PlayerModel.self) private var player
    let feed: FeedModel
    let title: String
    /// Home and Library, as opposed to a page opened from them.
    var isMainScreen = false

    private var showsLocalLibrary: Bool {
        isMainScreen && player.sources.contains { $0.isSelected && $0.isLocalLibrary }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if let state = feed.state {
                    if hasContent(state) {
                        FeedRows(feed: feed, state: state)
                    } else {
                        // Leaves room for the header, so messages sit near the middle of the window.
                        message(state)
                            .frame(maxWidth: .infinity)
                            .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .id(feed.state?.selectedTabId)
        .navigationTitle(title)
        .hidesToolbarTitle()
        .softTopEdge()
        .toolbar { FilterField(feed: feed, title: title) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text(title)
                    .font(.system(size: 34, weight: .bold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let state = feed.state, state.canPlayAll {
                    Button("Play", systemImage: "play.fill") { feed.playAll(shuffle: false) }
                        .glassButton(isProminent: true)
                    Button("Shuffle", systemImage: "shuffle") { feed.playAll(shuffle: true) }
                        .glassButton()
                }
            }
            .controlSize(.large)
            .padding(.horizontal, pageMargin)
            if let state = feed.state, state.tabs.count > 1 {
                TabStrip(feed: feed, state: state)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func hasContent(_ state: EchoFeedState) -> Bool {
        !state.rows.isEmpty || (state.canFilter && state.errorTitle == nil)
    }

    @ViewBuilder private func message(_ state: EchoFeedState) -> some View {
        if state.errorTitle == nil, showsLocalLibrary, let folders = player.musicFolders,
           folders.folders.isEmpty || folders.isScanning {
            MusicFolderPrompt(folders: folders)
        } else if let error = state.errorTitle {
            LoadErrorView(
                title: "Couldn’t Load \(title)", error: error, signInExtensionId: state.signInExtensionId
            ) {
                feed.retry()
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
    }
}

struct FilterField: ToolbarContent {
    @Environment(NavigationModel.self) private var navigation
    let feed: FeedModel
    /// The page it searches.
    let title: String

    var body: some ToolbarContent {
        // Without a title, nothing else pushes the filter to the trailing edge.
        if #available(macOS 26, *) { ToolbarSpacer(.flexible) } else { ToolbarItem { Spacer() } }
        ToolbarItem(placement: .primaryAction) {
            // The toolbar stays in front of the full player.
            if !navigation.showsPlayer, let state = feed.state, state.canFilter {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(
                        "Find in \(title)",
                        text: Binding(get: { state.filterText }, set: { feed.setFilterText($0) }),
                        prompt: Text("Find in \(title)")
                    )
                    .onSubmit { feed.submitFilter() }
                    .textFieldStyle(.plain)
                }
                .padding(.horizontal, 10)
                .frame(width: 220)
                .help("Find in \(title)")
            }
        }
        DockedPanelGap()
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
                Text("Choose a folder and SwiftEcho will add the music inside it.")
            } actions: {
                Button("Add Music Folder…") { player.isChoosingFolder = true }.glassButton(isProminent: true)
            }
        }
    }
}

struct TabStrip: View {
    let feed: FeedModel
    let state: EchoFeedState

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(state.tabs, id: \.id) { tab in
                        let isSelected = tab.id == state.selectedTabId
                        Button { feed.selectTab(tab.id) } label: {
                            Text(tab.title)
                                .fontWeight(.medium)
                                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .capsule)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, pageMargin)
            }
            .scrollIndicators(.never)
            .onAppear { if let id = state.selectedTabId { reader.scrollTo(id) } }
        }
    }
}

struct FeedRows: View {
    let feed: FeedModel
    let state: EchoFeedState
    var trackStyle = TrackStyle.artwork
    /// Whether rows are grids even where the extension asks for ones that scroll sideways.
    var showsAll = false

    var body: some View {
        ForEach(state.rows, id: \.id) {
            FeedRowView(feed: feed, row: $0, trackStyle: trackStyle, showsAll: showsAll)
        }
        footer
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
        } else if let error = state.errorTitle, state.signInExtensionId != nil {
            LoadErrorView(title: "Couldn’t Load", error: error, signInExtensionId: state.signInExtensionId) {
                feed.retry()
            }
            .frame(maxWidth: .infinity)
        } else if let error = state.errorTitle {
            Text(error)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(40)
        }
    }
}
