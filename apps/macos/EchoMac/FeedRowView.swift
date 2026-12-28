import EchoKit
import SwiftUI

private let sideMargin = 20.0

struct FeedRowView: View {
    @Environment(NavigationModel.self) private var navigation
    let feed: FeedModel
    let row: EchoFeedRow

    var body: some View {
        if !row.title.isEmpty { header }
        switch row.kind {
        case .tracks: tracks
        case .categories: cards(minWidth: 150, maxWidth: 220) { CategoryTile(card: $0) }
        case .shelf: cards(minWidth: 140, maxWidth: 190) { MediaCardView(feed: feed, card: $0) }
        default: EmptyView()
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.title2.weight(.semibold))
                if let subtitle = row.subtitle {
                    Text(subtitle).foregroundStyle(.secondary)
                }
            }
            .accessibilityAddTraits(.isHeader)
            Spacer()
            if let more = row.more {
                Button("See All") { navigation.open(more) }.buttonStyle(.link)
            }
        }
        .padding(.horizontal, sideMargin)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func cards(
        minWidth: Double,
        maxWidth: Double,
        @ViewBuilder card: @escaping (EchoMediaCard) -> some View
    ) -> some View {
        if row.isGrid {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: 16, alignment: .top)],
                alignment: .leading,
                spacing: 16
            ) {
                ForEach(row.cards, id: \.id) { card($0) }
            }
            .padding(.horizontal, sideMargin)
            .padding(.bottom, 16)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(row.cards, id: \.id) { card($0).frame(width: minWidth + 10) }
                }
                .padding(.horizontal, sideMargin)
                .padding(.bottom, 16)
            }
        }
    }

    /// Track lists scroll sideways in columns of four, unless the extension asks for a plain list.
    @ViewBuilder private var tracks: some View {
        if row.isGrid || row.cards.count <= 4 {
            ForEach(row.cards, id: \.id) { TrackRowView(feed: feed, card: $0) }
                .padding(.horizontal, sideMargin - 8)
        } else {
            ScrollView(.horizontal) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(TrackRowView.height), spacing: 0), count: 4)) {
                    ForEach(row.cards, id: \.id) { TrackRowView(feed: feed, card: $0).frame(width: 320) }
                }
                .padding(.horizontal, sideMargin - 8)
                .padding(.bottom, 16)
            }
        }
    }
}

private struct TrackRowView: View {
    static let height = 52.0

    @Environment(PlayerModel.self) private var player
    @State private var isHovered = false
    let feed: FeedModel
    let card: EchoMediaCard

    private var isCurrent: Bool { card.trackKey != nil && card.trackKey == player.trackKey }

    var body: some View {
        Button { feed.play(card) } label: {
            HStack(spacing: 10) {
                ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.symbol, maxPixels: 96)
                    .overlay { if isHovered || isCurrent { PlayBadge(isCurrent: isCurrent, isHovered: isHovered) } }
                    .frame(width: 40, height: 40)
                    .clipShape(.rect(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    if let subtitle = card.subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if let duration = card.duration {
                    Text(duration).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.height)
            .background(isHovered ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!card.isPlayable)
        .onHover { isHovered = $0 }
        .accessibilityLabel(card.accessibilityName)
    }
}

/// Clicking plays it. Albums, artists and playlists get their own pages later.
private struct MediaCardView: View {
    @Environment(PlayerModel.self) private var player
    @State private var isHovered = false
    let feed: FeedModel
    let card: EchoMediaCard

    private var isCurrent: Bool { card.trackKey != nil && card.trackKey == player.trackKey }
    private var isArtist: Bool { card.kind == .artist }

    var body: some View {
        Button { feed.play(card) } label: {
            VStack(alignment: isArtist ? .center : .leading, spacing: 2) {
                ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.symbol, maxPixels: 400)
                    .overlay { if isHovered || isCurrent { PlayBadge(isCurrent: isCurrent, isHovered: isHovered) } }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(isArtist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 8)))
                    .padding(.bottom, 4)
                Text(card.title)
                    .fontWeight(.medium)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if let subtitle = card.subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!card.isPlayable)
        .onHover { isHovered = $0 }
        .help(card.title)
        .accessibilityLabel(card.accessibilityName)
    }
}

private struct PlayBadge: View {
    let isCurrent: Bool
    let isHovered: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
            Image(systemName: isCurrent && !isHovered ? "speaker.wave.2.fill" : "play.fill")
                .imageScale(.large)
                .foregroundStyle(.white)
        }
    }
}

private struct CategoryTile: View {
    @Environment(NavigationModel.self) private var navigation
    let card: EchoMediaCard

    var body: some View {
        Button {
            if let link = card.link { navigation.open(link) }
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).fontWeight(.semibold).lineLimit(2)
                    if let subtitle = card.subtitle {
                        Text(subtitle).font(.callout).opacity(0.8).lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(10)
                Spacer(minLength: 0)
                if card.artworkUri != nil {
                    ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.symbol, maxPixels: 160)
                        .frame(width: 64)
                }
            }
            .frame(height: 64)
            .foregroundStyle(color == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .background(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.quaternary))
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(card.link == nil)
        .help(card.title)
    }

    /// Slightly darkened, so white text stays readable on the brighter colours extensions send.
    private var color: Color? {
        guard let hex = card.colorHex?.trimmingCharacters(in: ["#", " "]),
              hex.count == 6 || hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
        func channel(_ shift: UInt32) -> Double { Double((value >> shift) & 0xFF) / 255 * 0.8 }
        return Color(red: channel(16), green: channel(8), blue: channel(0))
    }
}

private extension EchoMediaCard {
    var symbol: String {
        switch kind {
        case .album: "square.stack"
        case .artist: "music.mic"
        case .playlist: "music.note.list"
        case .radio: "dot.radiowaves.left.and.right"
        case .category: "square.grid.2x2"
        default: "music.note"
        }
    }

    var accessibilityName: String { [title, subtitle].compactMap(\.self).joined(separator: ", ") }
}
