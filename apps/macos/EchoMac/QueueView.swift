import EchoKit
import SwiftUI

/// Opens at what plays next. What already played is above, a scroll away.
struct QueueView: View {
    @Environment(PlayerModel.self) private var player
    @State private var listHeight = 0.0
    @State private var hasScrolled = false

    private static let rowHeight = 48.0
    private static let endID: Int32 = -2

    private var currentIndex: Int { player.queue.firstIndex { $0.id == player.entryId } ?? -1 }

    var body: some View {
        let upcoming = player.queue.count - currentIndex - 1
        VStack(spacing: 0) {
            header(hasUpcoming: upcoming > 0)
            Divider()
            list(upcoming: upcoming)
        }
        .padding(.horizontal, 6)
    }

    private func header(hasUpcoming: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Continue Playing").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let source = player.sourceTitle {
                    Text("From \(source)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Button("Clear") { player.clearUpcoming() }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .disabled(!hasUpcoming)
                .help("Remove Everything After This Song")
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 9)
    }

    private func list(upcoming: Int) -> some View {
        let current = currentIndex
        return ScrollViewReader { reader in
            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, item in
                    QueueRow(item: item, isCurrent: index == current, hasPlayed: index < current)
                        .frame(height: Self.rowHeight)
                        .modifier(PlainRow())
                        .onAppear { if index >= player.queue.count - 5 { player.loadMoreQueue() } }
                }
                .onMove { source, destination in
                    guard let from = source.first else { return }
                    // SwiftUI counts the gap the row leaves behind.
                    player.moveQueueItem(player.queue[from], to: destination > from ? destination - 1 : destination)
                }
                // Fills up a short queue, so it can still scroll past what already played.
                Text(upcoming == 0 ? "Nothing Up Next" : "")
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .frame(height: max(listHeight - Double(upcoming) * Self.rowHeight, 40), alignment: .top)
                    .modifier(PlainRow())
                    .id(Self.endID)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, Self.rowHeight)
            .scrollContentBackground(.hidden)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { listHeight = $0 }
            .fadesEdges(top: 0, bottom: 60)
            // Shows up in its place, rather than jumping there in view.
            .opacity(hasScrolled ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: hasScrolled)
            .task(id: listHeight) {
                guard listHeight > 0, !hasScrolled else { return }
                // The list only knows its rows once it has been laid out, and ignores this before then.
                for delay in [60, 200] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled else { return }
                    reader.scrollTo(nextID, anchor: .top)
                }
                hasScrolled = true
            }
            .onChange(of: player.entryId) { withAnimation { reader.scrollTo(nextID, anchor: .top) } }
        }
    }

    private var nextID: Int32 {
        let next = currentIndex + 1
        return player.queue.indices.contains(next) ? player.queue[next].id : Self.endID
    }
}

private struct PlainRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
    }
}

private struct QueueRow: View {
    @Environment(PlayerModel.self) private var player
    @State private var isHovered = false
    let item: EchoQueueItem
    let isCurrent: Bool
    let hasPlayed: Bool

    private var byline: String { [item.artist, item.album].filter { !$0.isEmpty }.joined(separator: " — ") }

    var body: some View {
        HStack(spacing: 12) {
            Button { player.playQueueItem(item) } label: {
                ArtworkImage(uri: item.artworkUri, headers: item.artworkHeaders, symbol: "music.note", maxPixels: 96)
                    .overlay {
                        if isCurrent || isHovered {
                            Color.black.opacity(0.4)
                            Image(systemName: isCurrent && !isHovered ? "speaker.wave.2.fill" : "play.fill")
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(.rect(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(item.title)")
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                    if !byline.isEmpty { Text(byline).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if isHovered, !isCurrent {
                    Button("Remove", systemImage: "xmark") { player.removeQueueItem(item) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Remove from Queue")
                }
                Menu("More", systemImage: "ellipsis") { actions }
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(PlayerButtonStyle(size: 26, isSecondary: true))
                    .fixedSize()
            }
            .frame(maxHeight: .infinity)
            // Lines up with the text, not the artwork.
            .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 1) }
        }
        .opacity(hasPlayed && !isHovered ? 0.5 : 1)
        .padding(.horizontal, 6)
        .background(.primary.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 6))
        .contentShape(.rect)
        .onTapGesture(count: 2) { player.playQueueItem(item) }
        .onHover { isHovered = $0 }
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        Button("Play", systemImage: "play") { player.playQueueItem(item) }
        PageLinks(album: item.albumLink, artists: item.artistLinks)
        Divider()
        Button("Remove from Queue", systemImage: "minus.circle") { player.removeQueueItem(item) }.disabled(isCurrent)
    }
}
