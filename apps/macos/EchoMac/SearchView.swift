import EchoKit
import SwiftUI

struct SearchView: View {
    @Environment(NavigationModel.self) private var navigation
    let search: SearchModel
    @FocusState private var isFocused: Bool
    /// The suggestion picked with the arrow keys.
    @State private var highlighted: Int?

    private var suggestions: [EchoSuggestion] {
        guard let state = search.state, state.isSuggesting else { return [] }
        return state.suggestions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Stays above the scrolling results, so changing tabs never takes the focus away.
            VStack(alignment: .leading, spacing: 14) {
                Text("Search").font(.system(size: 34, weight: .bold)).accessibilityAddTraits(.isHeader)
                field
            }
            .padding(.horizontal, pageMargin)
            .padding(.top, 8)
            if suggestions.isEmpty {
                results
            } else {
                suggestionList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle("Search")
        .hidesToolbarTitle()
        .toolbarBackground(.hidden, for: .windowToolbar)
        .task(id: search.wantsFocus) { await takeFocus() }
        .onChange(of: isFocused) { if isFocused { search.openSuggestions() } }
        .onChange(of: suggestions) { highlighted = nil }
    }

    private func takeFocus() async {
        guard search.wantsFocus else { return }
        // The sidebar takes the focus when its selection changes, so wait until it has.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        isFocused = true
        search.wantsFocus = false
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(
                "Search",
                text: Binding(get: { search.text }, set: { search.type($0) }),
                prompt: Text(search.state?.extensionName.map { "Songs, artists, albums on \($0)" } ?? "Search")
            )
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onSubmit(submit)
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.escape) {
                search.closeSuggestions()
                isFocused = false
                return .handled
            }
            if !search.text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") {
                    search.clear()
                    isFocused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .font(.title3)
        .padding(.horizontal, 14)
        .frame(maxWidth: 620)
        .frame(height: 40)
        .glass(in: .capsule)
        .disabled(search.state?.isSupported != true)
    }

    private func submit() {
        if let highlighted, suggestions.indices.contains(highlighted) {
            choose(suggestions[highlighted])
        } else {
            search.submit(search.text)
        }
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        guard !suggestions.isEmpty else { return .ignored }
        let next = (highlighted ?? (step > 0 ? -1 : suggestions.count)) + step
        // Moving past either end goes back to what was typed.
        highlighted = suggestions.indices.contains(next) ? next : nil
        return .handled
    }

    private func choose(_ suggestion: EchoSuggestion) {
        if let page = suggestion.page {
            navigation.open(page)
        } else if suggestion.kind != nil {
            search.play(suggestion)
        } else {
            search.submit(suggestion.title)
        }
    }

    private var suggestionList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if search.text.isEmpty {
                    Text("Recent Searches").font(.title2.bold()).padding(.leading, 10).padding(.bottom, 6)
                }
                ForEach(Array(suggestions.enumerated()), id: \.element) { index, suggestion in
                    SuggestionRow(
                        suggestion: suggestion,
                        isHighlighted: index == highlighted,
                        onChoose: { choose(suggestion) },
                        onDelete: { search.delete(suggestion) }
                    )
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, pageMargin - 10)
            .padding(.vertical, 20)
        }
        .fadesTop(over: 20)
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let state = search.results.state {
                    if state.tabs.count > 1 { TabStrip(feed: search.results, state: state).padding(.bottom, 10) }
                    if !state.rows.isEmpty {
                        FeedRows(feed: search.results, state: state)
                    } else {
                        message(state)
                            .frame(maxWidth: .infinity)
                            .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .id([search.state?.query, search.results.state?.selectedTabId])
        .fadesTop(over: 20)
    }

    @ViewBuilder private func message(_ state: EchoFeedState) -> some View {
        if let error = state.errorTitle {
            ContentUnavailableView {
                Label("Couldn’t Search", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { search.results.retry() }.glassButton()
            }
        } else if let title = state.emptyTitle {
            ContentUnavailableView(
                title, systemImage: "magnifyingglass", description: state.emptyMessage.map(Text.init)
            )
        } else {
            ProgressView()
        }
    }
}

private struct SuggestionRow: View {
    let suggestion: EchoSuggestion
    let isHighlighted: Bool
    let onChoose: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChoose) {
                HStack(spacing: 12) {
                    icon.frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(suggestion.title)
                        if let subtitle = suggestion.subtitle {
                            Text(subtitle).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if suggestion.isRecent, isHovered || isHighlighted {
                Button("Remove", systemImage: "xmark", action: onDelete)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove from Recent Searches")
                    .padding(8)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: suggestion.kind == nil ? 40 : 50)
        .background(.primary.opacity(isHighlighted ? 0.14 : isHovered ? 0.07 : 0), in: .rect(cornerRadius: 8))
        .onHover { isHovered = $0 }
        .contextMenu {
            if suggestion.isRecent { Button("Remove from Recent Searches", action: onDelete) }
        }
    }

    @ViewBuilder private var icon: some View {
        if let kind = suggestion.kind {
            ArtworkImage(
                uri: suggestion.artworkUri, headers: suggestion.artworkHeaders, symbol: kind.symbol, maxPixels: 96
            )
            .clipShape(kind == .artist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 5)))
        } else {
            Image(systemName: suggestion.isRecent ? "clock" : "magnifyingglass").foregroundStyle(.secondary)
        }
    }
}
