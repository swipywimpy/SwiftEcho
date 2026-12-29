import EchoKit
import SwiftUI

/// The field sits in the toolbar, and suggestions drop down from it over the page.
struct SearchView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.fullPageWidth) private var fullPageWidth
    let search: SearchModel
    /// The suggestion picked with the arrow keys.
    @State private var highlighted: Int?
    @State private var pageFrame = CGRect.zero
    @State private var fieldAnchor = WindowAnchor()

    /// Searches first, then the items that match directly.
    private var suggestions: [EchoSuggestion] {
        guard let state = search.state, state.isSuggesting, !search.text.isEmpty else { return [] }
        return state.suggestions.filter { $0.kind == nil } + state.suggestions.filter { $0.kind != nil }
    }

    /// Past a few extensions the sidebar's menu is the better place to switch.
    private var showsSources: Bool { (2...4).contains(player.sources.count) && freeWidth > 740 }
    /// What the panel leaves over, until it has closed all the way. The field has no room to spare before.
    private var freeWidth: Double { fullPageWidth - (navigation.hasToolbarGap ? DockedPanel.width : navigation.dockedPanelWidth) }

    var body: some View {
        ScrollView {
            Group {
                if keepsRows {
                    VStack(alignment: .leading, spacing: 0) { content }
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) { content }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .id([search.state?.query, search.results.state?.selectedTabId])
        .softTopEdge()
        .overlay(alignment: .topLeading) { suggestionPanel }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pageFrame = $0 }
        .navigationTitle("Search")
        .hidesToolbarTitle()
        .toolbar {
            // The toolbar stays in front of the full player.
            if !navigation.showsPlayer {
                ToolbarItem(placement: .principal) {
                    SearchField(search: search, anchor: fieldAnchor, onSubmit: submit, onMove: moveHighlight)
                        .modifier(SearchFieldSize(pageWidth: fullPageWidth, showsSources: showsSources))
                }
                if showsSources {
                    ToolbarItem(placement: .primaryAction) { sourcePicker }
                }
            }
            DockedPanelGap()
        }
        .task(id: search.wantsFocus) { await takeFocus() }
        .onChange(of: suggestions) { highlighted = nil }
        .onDisappear { search.closeSuggestions() }
    }

    private func takeFocus() async {
        guard search.wantsFocus else { return }
        // The sidebar takes the focus when its selection changes, so wait until it has.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        fieldAnchor.focusTextField()
        search.wantsFocus = false
    }

    // MARK: Toolbar

    private var sourcePicker: some View {
        @Bindable var player = player
        return Picker("Extension", selection: $player.selectedSource) {
            ForEach(player.sources, id: \.id) { Text($0.name).tag($0.id) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Choose which extension to search")
    }

    // MARK: Suggestions

    @ViewBuilder private var suggestionPanel: some View {
        if !suggestions.isEmpty {
            let field = fieldAnchor.frame ?? CGRect(x: pageFrame.midX - 100, y: 0, width: 200, height: 0)
            ZStack(alignment: .topLeading) {
                // A click anywhere else closes the panel.
                Color.clear.contentShape(.rect).onTapGesture(perform: dismissSuggestions)
                SuggestionPanel(
                    suggestions: suggestions,
                    typed: search.text,
                    highlighted: highlighted,
                    onChoose: choose
                )
                .frame(width: field.width)
                .offset(x: field.minX - pageFrame.minX)
                .padding(.bottom, 12)
            }
        }
    }

    private func dismissSuggestions() {
        search.closeSuggestions()
        fieldAnchor.endEditing()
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
            dismissSuggestions()
        } else {
            search.submit(suggestion.title)
        }
    }

    // MARK: Page

    /// While browsing, rows out of sight stay loaded, so that they glide along with the rest when the docked panel moves.
    private var keepsRows: Bool {
        guard search.state?.query.isEmpty == true, let state = search.results.state else { return false }
        return !state.canLoadMore && state.rows.reduce(0) { $0 + $1.cards.count } <= 150
    }

    @ViewBuilder private var content: some View {
        if search.state?.query.isEmpty == true { recents }
        results
    }

    @ViewBuilder private var recents: some View {
        if let queries = search.state?.recentQueries, !queries.isEmpty {
            HStack {
                Text("Recently Searched").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") { search.clearRecents() }
                    .buttonStyle(.plain)
                    .fontWeight(.medium)
                    .foregroundStyle(.tint)
                    .help("Clear Recent Searches")
            }
            .padding(.horizontal, pageMargin)
            .padding(.bottom, 10)
            Shelf(items: queries, id: \.self, itemWidth: 246, spacing: 20) { query in
                RecentCard(query: query) { search.submit(query) } onDelete: { search.deleteRecent(query) }
            }
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder private var results: some View {
        if let state = search.results.state {
            if state.tabs.count > 1 { TabStrip(feed: search.results, state: state).padding(.bottom, 10) }
            if !state.rows.isEmpty {
                // Charts and the like are there to look through. Results stay short.
                FeedRows(feed: search.results, state: state, showsAll: search.state?.query.isEmpty == true)
            } else {
                message(state)
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
            }
        }
    }

    @ViewBuilder private func message(_ state: EchoFeedState) -> some View {
        if let error = state.errorTitle {
            LoadErrorView(title: "Couldn’t Search", error: error, signInExtensionId: state.signInExtensionId) {
                search.results.retry()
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

/// Follows the docked panel as it moves, without the whole page having to.
private struct SearchFieldSize: ViewModifier {
    @Environment(NavigationModel.self) private var navigation
    let pageWidth: Double
    let showsSources: Bool

    func body(content: Content) -> some View {
        let free = pageWidth - navigation.toolbarGap - (showsSources ? 540 : 90)
        content.frame(width: max(200, min(436, free)), height: 34)
    }
}

/// A view of its own, because the toolbar does not share the page's focus state.
private struct SearchField: View {
    let search: SearchModel
    let anchor: WindowAnchor
    let onSubmit: () -> Void
    let onMove: (Int) -> KeyPress.Result
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(
                "Search",
                text: Binding(get: { search.text }, set: { search.type($0) }),
                prompt: Text(search.state?.extensionName ?? "Search")
            )
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onSubmit(onSubmit)
            .onKeyPress(.downArrow) { onMove(1) }
            .onKeyPress(.upArrow) { onMove(-1) }
            .onKeyPress(.escape) {
                search.closeSuggestions()
                anchor.endEditing()
                return .handled
            }
            if !search.text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") {
                    search.clear()
                    anchor.focusTextField()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WindowAnchorView(anchor: anchor) }
        .overlay { Capsule().stroke(Color.accentColor.opacity(isFocused ? 0.8 : 0), lineWidth: 3) }
        .animation(.easeOut(duration: 0.15), value: isFocused)
        .disabled(search.state?.isSupported != true)
    }
}

private struct RecentCard: View {
    let query: String
    let onChoose: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 42, height: 42)
                    .background(.quaternary, in: .rect(cornerRadius: 4))
                Text(query).font(.title3).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .opacity(isHovered ? 0 : 1)
            }
            .padding(.horizontal, 14)
            .frame(height: 70)
            .background(.primary.opacity(isHovered ? 0.14 : 0.09), in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if isHovered {
                Button("Remove", systemImage: "xmark", action: onDelete)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .help("Remove from Recent Searches")
            }
        }
        .onHover { isHovered = $0 }
        .contextMenu { Button("Remove from Recent Searches", action: onDelete) }
    }
}

private struct SuggestionPanel: View {
    let suggestions: [EchoSuggestion]
    let typed: String
    let highlighted: Int?
    let onChoose: (EchoSuggestion) -> Void
    @State private var contentHeight = 0.0

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions.indices, id: \.self) { index in
                        // Lines set items apart from the searches and from each other.
                        if index > 0, suggestions[index].kind != nil {
                            Divider().padding(.horizontal, 10).padding(.vertical, 3)
                        }
                        SuggestionRow(
                            suggestion: suggestions[index],
                            typed: typed,
                            isHighlighted: index == highlighted
                        ) { onChoose(suggestions[index]) }
                        .id(index)
                    }
                }
                .padding(6)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(maxHeight: min(contentHeight, 522))
            .onChange(of: highlighted) { if let highlighted { reader.scrollTo(highlighted) } }
        }
        .clipShape(.rect(cornerRadius: 14))
        .glass(in: .rect(cornerRadius: 14))
    }
}

private struct SuggestionRow: View {
    let suggestion: EchoSuggestion
    let typed: String
    let isHighlighted: Bool
    let onChoose: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 7) {
                if let kind = suggestion.kind {
                    ArtworkImage(
                        uri: suggestion.artworkUri, headers: suggestion.artworkHeaders, symbol: kind.symbol, maxPixels: 96
                    )
                    .frame(width: 46, height: 46)
                    .clipShape(kind == .artist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 5)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(suggestion.title)
                        if let subtitle = suggestion.subtitle {
                            Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Image(systemName: suggestion.isRecent ? "clock" : "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    completion
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: suggestion.kind == nil ? 26 : 54)
            .background(.primary.opacity(isHighlighted ? 0.18 : isHovered ? 0.09 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    /// What was typed stands out from what choosing this would add.
    private var completion: Text {
        let title = suggestion.title
        guard let match = title.range(of: typed, options: [.caseInsensitive, .anchored]) else { return Text(title) }
        return Text(title[match]) + Text(title[match.upperBound...]).foregroundStyle(.secondary)
    }
}

/// Reaches a toolbar item from the page. SwiftUI's coordinate spaces and focus state stop at the toolbar.
@MainActor
private final class WindowAnchor {
    weak var view: NSView?

    /// From the window's top left corner.
    var frame: CGRect? {
        guard let view, let content = view.window?.contentView else { return nil }
        let frame = view.convert(view.bounds, to: nil)
        return CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }

    func focusTextField() {
        // The nearest ancestor holding a text field is the toolbar item itself.
        var ancestor = view?.superview
        while let current = ancestor {
            if let field = Self.textField(in: current) {
                current.window?.makeFirstResponder(field)
                return
            }
            ancestor = current.superview
        }
    }

    func endEditing() { view?.window?.makeFirstResponder(nil) }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(textField).first
    }
}

private struct WindowAnchorView: NSViewRepresentable {
    let anchor: WindowAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
