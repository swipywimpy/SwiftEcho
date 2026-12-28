import EchoKit
import SwiftUI

struct QueueView: View {
    @Environment(PlayerModel.self) private var player

    private var currentIndex: Int? { player.queue.firstIndex { $0.id == player.entryId } }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Queue") {
                Button("Clear") { player.clearUpcoming() }
                    .buttonStyle(.plain)
                    .fontWeight(.medium)
                    .foregroundStyle(.tint)
                    .disabled(currentIndex.map { $0 >= player.queue.count - 1 } ?? true)
                    .help("Remove Everything After This Song")
            }
            if player.queue.isEmpty {
                ContentUnavailableView(
                    "Queue Is Empty", systemImage: "list.bullet", description: Text("Play something to fill it.")
                )
                .frame(maxHeight: .infinity)
            } else {
                list
            }
        }
    }

    private var list: some View {
        let current = currentIndex ?? 0
        return ScrollViewReader { reader in
            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, item in
                    QueueRow(item: item, isCurrent: index == current, hasPlayed: index < current)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .listRowBackground(Color.clear)
                        .onAppear { if index >= player.queue.count - 5 { player.loadMoreQueue() } }
                }
                .onMove { source, destination in
                    guard let from = source.first else { return }
                    // SwiftUI counts the gap the row leaves behind.
                    player.moveQueueItem(player.queue[from], to: destination > from ? destination - 1 : destination)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onAppear { reader.scrollTo(player.entryId, anchor: .top) }
            .onChange(of: player.entryId) { _, id in withAnimation { reader.scrollTo(id, anchor: .top) } }
        }
    }
}

private struct QueueRow: View {
    @Environment(PlayerModel.self) private var player
    @State private var isHovered = false
    let item: EchoQueueItem
    let isCurrent: Bool
    let hasPlayed: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button { player.playQueueItem(item) } label: {
                ArtworkImage(uri: item.artworkUri, headers: item.artworkHeaders, symbol: "music.note", maxPixels: 96)
                    .overlay {
                        if isCurrent || isHovered {
                            Color.black.opacity(0.4)
                            Image(systemName: isCurrent && !isHovered ? "speaker.wave.2.fill" : "play.fill")
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(item.title)")
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .fontWeight(isCurrent ? .semibold : .regular)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if !item.artist.isEmpty { Text(item.artist).font(.callout).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if isHovered, !isCurrent {
                Button("Remove", systemImage: "xmark") { player.removeQueueItem(item) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove from Queue")
            } else if let duration = item.duration {
                Text(duration).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .opacity(hasPlayed && !isHovered ? 0.5 : 1)
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(.primary.opacity(isHovered ? 0.1 : 0), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onTapGesture(count: 2) { player.playQueueItem(item) }
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Play", systemImage: "play") { player.playQueueItem(item) }
            Button("Remove from Queue", systemImage: "minus.circle") { player.removeQueueItem(item) }.disabled(isCurrent)
        }
    }
}
