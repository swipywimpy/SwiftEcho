import EchoKit
import SwiftUI

/// Distance between a page's content and its edges.
let pageMargin = 28.0

enum TrackStyle: Equatable {
    case artwork
    /// Track numbers instead of artwork, for albums. Leaves out `artist`, who is named above the list.
    case numbered(artist: String)
}

struct FeedRowView: View {
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.fullPageWidth) private var fullPageWidth
    let feed: FeedModel
    let row: EchoFeedRow
    var trackStyle = TrackStyle.artwork
    /// Lays every row out in full, so one scroll down the page passes everything.
    var showsAll = false

    private var isGrid: Bool { row.isGrid || showsAll }
    /// Whether every card only says again what the header does, such as "Music Charts" under "Music Charts US".
    private var repeatsHeader: Bool {
        guard let subtitle = row.cards.first?.subtitle, !subtitle.isEmpty else { return false }
        return row.title.localizedCaseInsensitiveContains(subtitle) && row.cards.allSatisfy { $0.subtitle == subtitle }
    }

    var body: some View {
        if !row.title.isEmpty { header }
        switch row.kind {
        case .tracks: tracks
        case .categories: cards(minWidth: 180, maxWidth: 260) { CategoryTile(card: $0) }
        case .shelf:
            let showsSubtitle = !repeatsHeader
            cards(minWidth: 150, maxWidth: 210) { MediaCardView(feed: feed, card: $0, showsSubtitle: showsSubtitle) }
        case .canvas: ExtensionCanvas(feed: feed, row: row)
        default: EmptyView()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let more = row.more {
                Button { navigation.open(more) } label: {
                    HStack(spacing: 5) {
                        Text(row.title)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .font(.title2.bold())
                .help("See All")
                .accessibilityLabel("\(row.title), See All")
            } else {
                Text(row.title).font(.title2.bold())
            }
            if let subtitle = row.subtitle {
                Text(subtitle).foregroundStyle(.secondary)
            }
        }
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, pageMargin)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func cards(
        minWidth: Double,
        maxWidth: Double,
        @ViewBuilder card: @escaping (EchoMediaCard) -> some View
    ) -> some View {
        if isGrid {
            Group {
                let columns = columns(minWidth: minWidth, maxWidth: maxWidth, spacing: 20, margin: pageMargin)
                if row.cards.count <= 60 {
                    CardGrid(columns: columns, spacing: 20, lineSpacing: 22) {
                        ForEach(row.cards, id: \.id) { card($0) }
                    }
                } else {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.fixed(columns.width), spacing: 20, alignment: .top), count: columns.count
                        ),
                        alignment: .leading,
                        spacing: 22
                    ) {
                        ForEach(row.cards, id: \.id) { card($0) }
                    }
                }
            }
            // The page decides how wide it is, never the cards in it.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, pageMargin)
            .padding(.bottom, 12)
        } else {
            Shelf(items: row.cards, id: \.id, itemWidth: minWidth + 20, spacing: 20, card: card)
        }
    }

    /// As many columns as fit once the docked panel has finished moving. Knowing that from the start lets every card
    /// go straight to its new place. Beside the panel they stay as close as they can to the size they had without it.
    private func columns(minWidth: Double, maxWidth: Double, spacing: Double, margin: Double) -> CardColumns {
        func columns(_ width: Double, _ count: Double) -> CardColumns {
            let count = max(count, 1)
            return CardColumns(count: Int(count), width: min(max((width + spacing) / count - spacing, 0), maxWidth))
        }
        let full = fullPageWidth - margin * 2, beside = full - navigation.dockedPanelWidth
        let usual = columns(full, ((full + spacing) / (minWidth + spacing)).rounded(.down))
        guard beside < full else { return usual }
        return columns(beside, ((beside + spacing) / (usual.width + spacing)).rounded())
    }

    /// Track lists scroll sideways in columns of four, unless the extension asks for a plain list.
    @ViewBuilder private var tracks: some View {
        if isGrid || row.cards.count <= 4 {
            // A page of tracks stays one list. A titled section fills wide windows with columns.
            let columns = columns(minWidth: 330, maxWidth: .infinity, spacing: 12, margin: pageMargin - 8)
            LazyVGrid(
                columns: row.title.isEmpty
                    ? [GridItem(.flexible())]
                    : Array(repeating: GridItem(.fixed(columns.width), spacing: 12), count: columns.count),
                spacing: 0
            ) {
                ForEach(Array(row.cards.enumerated()), id: \.element.id) { index, card in
                    if card.kind == .track {
                        TrackRowView(feed: feed, card: card, style: trackStyle, position: index + 1)
                    } else {
                        MediaRowView(feed: feed, card: card)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, pageMargin - 8)
        } else {
            Shelf(items: row.cards, id: \.id, itemWidth: 330, spacing: 12, lines: 4, margin: pageMargin - 8) {
                TrackRowView(feed: feed, card: $0)
            }
        }
    }
}

private struct CardColumns {
    let count: Int
    let width: Double
}

/// Unlike a lazy grid, it keeps the cards that are out of sight, which can then glide in and out of view.
private struct CardGrid: Layout {
    let columns: CardColumns
    let spacing: Double
    let lineSpacing: Double

    private func lineHeights(_ subviews: Subviews) -> [Double] {
        stride(from: 0, to: subviews.count, by: columns.count).map { start in
            subviews[start..<min(start + columns.count, subviews.count)]
                .map { $0.sizeThatFits(.init(width: columns.width, height: nil)).height }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = lineHeights(subviews)
        return CGSize(
            width: proposal.replacingUnspecifiedDimensions(by: .zero).width,
            height: heights.reduce(0, +) + lineSpacing * Double(max(heights.count - 1, 0))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (line, height) in lineHeights(subviews).enumerated() {
            for column in 0..<columns.count where line * columns.count + column < subviews.count {
                subviews[line * columns.count + column].place(
                    at: CGPoint(x: bounds.minX + Double(column) * (columns.width + spacing), y: y),
                    proposal: .init(width: columns.width, height: nil)
                )
            }
            y += height + lineSpacing
        }
    }
}

/// A row that scrolls sideways, with arrows on hover so a plain mouse can page through it.
struct Shelf<Item, Card: View>: View {
    let items: [Item]
    let id: KeyPath<Item, String>
    let itemWidth: Double
    let spacing: Double
    var lines = 1
    var margin = pageMargin
    @ViewBuilder let card: (Item) -> Card

    @State private var isHovered = false
    @State private var width = 0.0
    /// The column at the leading edge.
    @State private var column: Int?

    private var columns: [[Item]] {
        stride(from: 0, to: items.count, by: lines).map { Array(items[$0..<min($0 + lines, items.count)]) }
    }

    var body: some View {
        let columns = columns
        let visible = max(1, Int((width - margin * 2 + spacing) / (itemWidth + spacing)))
        let last = max(0, columns.count - visible)
        let current = min(column ?? 0, last)
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) {
                ForEach(columns.indices, id: \.self) { index in
                    VStack(spacing: 0) {
                        ForEach(columns[index], id: id) { card($0) }
                    }
                    .frame(width: itemWidth)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $column, anchor: .leading)
        .scrollIndicators(.never)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .leading) {
            if isHovered, current > 0 {
                arrow("Scroll Back", "chevron.left") { column = max(0, current - visible) }
            }
        }
        .overlay(alignment: .trailing) {
            if isHovered, current < last {
                arrow("Scroll Forward", "chevron.right") { column = min(last, current + visible) }
            }
        }
        .onHover { isHovered = $0 }
        .padding(.bottom, 12)
    }

    private func arrow(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth, action) } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .fontWeight(.semibold)
                .frame(width: 30, height: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glass(in: .capsule, isInteractive: true)
        .padding(.horizontal, 6)
    }
}

private struct TrackRowView: View {
    @Environment(PlayerModel.self) private var player
    @State private var isHovered = false
    let feed: FeedModel
    let card: EchoMediaCard
    var style = TrackStyle.artwork
    var position = 0

    private var isCurrent: Bool { card.trackKey != nil && card.trackKey == player.trackKey }
    private var isNumbered: Bool { style != .artwork }

    var body: some View {
        Button { feed.play(card) } label: {
            HStack(spacing: 10) {
                if isNumbered {
                    number.frame(width: 28)
                } else {
                    ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.kind.symbol, maxPixels: 96)
                        .overlay { if isHovered || isCurrent { PlayBadge(isCurrent: isCurrent, isHovered: isHovered) } }
                        .frame(width: 40, height: 40)
                        .clipShape(.rect(cornerRadius: 5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    if let subtitle = card.subtitle, style != .numbered(artist: subtitle) {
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
            .frame(height: isNumbered ? 44 : 52)
            .background(background, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!card.isPlayable)
        .onHover { isHovered = $0 }
        .contextMenu { TrackMenuItems(feed: feed, card: card) }
        .accessibilityLabel(card.accessibilityName)
    }

    /// Album rows alternate, since they have no artwork to tell them apart.
    private var background: AnyShapeStyle {
        if isHovered { return AnyShapeStyle(.quaternary) }
        return isNumbered && position % 2 == 1 ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear)
    }

    @ViewBuilder private var number: some View {
        if isCurrent && !isHovered {
            Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
        } else if isHovered {
            Image(systemName: "play.fill")
        } else {
            Text("\(card.trackNumber?.intValue ?? position)").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// An album, artist, playlist or radio among tracks, told apart by the symbol before its name. Artists are round.
private struct MediaRowView: View {
    @Environment(NavigationModel.self) private var navigation
    @State private var isHovered = false
    let feed: FeedModel
    let card: EchoMediaCard

    var body: some View {
        Button {
            if let page = card.page { navigation.open(page) } else { feed.play(card) }
        } label: {
            HStack(spacing: 10) {
                ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.kind.symbol, maxPixels: 96)
                    .frame(width: 40, height: 40)
                    .clipShape(card.kind == .artist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 5)))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if card.kind != .artist {
                            Image(systemName: card.kind.symbol).foregroundStyle(.secondary)
                        }
                        Text(card.title)
                    }
                    if let subtitle = card.subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 8)
            .frame(height: 52)
            .background(isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Over the button rather than in it, so it can play what the row would open.
        .overlay(alignment: .trailing) {
            if card.isPlayable {
                Button { feed.play(card) } label: {
                    Image(systemName: "play.fill").frame(width: 32, height: 32).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(isHovered ? .primary : .secondary)
                .help("Play")
                .accessibilityLabel("Play \(card.title)")
            }
        }
        .onHover { isHovered = $0 }
        .contextMenu { TrackMenuItems(feed: feed, card: card) }
        .accessibilityLabel(card.accessibilityName)
    }
}

private struct TrackMenuItems: View {
    let feed: FeedModel
    let card: EchoMediaCard

    var body: some View {
        Button("Play", systemImage: "play") { feed.play(card) }.disabled(!card.isPlayable)
        if card.kind == .track {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { feed.playNext(card) }
                .disabled(!card.isPlayable)
            Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") { feed.addToQueue(card) }
                .disabled(!card.isPlayable)
            Divider()
            PageLinks(album: card.albumLink, artists: card.artistLinks)
        }
    }
}

/// Opens albums, artists and playlists, and plays tracks and radios.
private struct MediaCardView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation
    @State private var isHovered = false
    let feed: FeedModel
    let card: EchoMediaCard
    var showsSubtitle = true

    private var isCurrent: Bool { card.trackKey != nil && card.trackKey == player.trackKey }
    private var isArtist: Bool { card.kind == .artist }
    private var shape: AnyShape { isArtist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 10)) }

    var body: some View {
        Button {
            if let page = card.page { navigation.open(page) } else { feed.play(card) }
        } label: {
            VStack(alignment: isArtist ? .center : .leading, spacing: 2) {
                ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.kind.symbol, maxPixels: 400)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(shape)
                    .overlay { shape.stroke(.primary.opacity(0.1), lineWidth: 0.5) }
                    .padding(.bottom, 5)
                Text(card.title)
                    .fontWeight(.medium)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if showsSubtitle, let subtitle = card.subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!card.isPlayable)
        // Over the button rather than in it, so it can play what the card would open.
        .overlay(alignment: .top) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: isArtist ? .center : .bottomLeading) {
                    if card.isPlayable, isHovered || isCurrent { playButton }
                }
        }
        .onHover { isHovered = $0 }
        .contextMenu { TrackMenuItems(feed: feed, card: card) }
        .help(card.title)
        .accessibilityLabel(card.accessibilityName)
    }

    private var playButton: some View {
        Button { feed.play(card) } label: {
            Image(systemName: isCurrent && !isHovered ? "speaker.wave.2.fill" : "play.fill")
                .frame(width: 34, height: 34)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glass(in: .circle, isInteractive: true)
        .padding(8)
        .accessibilityLabel("Play \(card.title)")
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
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title).fontWeight(.bold).lineLimit(2)
                if let subtitle = card.subtitle {
                    Text(subtitle).font(.caption).opacity(0.85).lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.3), radius: 3)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 111, alignment: .bottom)
            .background {
                color
                if card.artworkUri != nil {
                    ArtworkImage(uri: card.artworkUri, headers: card.artworkHeaders, symbol: card.kind.symbol, maxPixels: 400)
                    LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                }
            }
            .clipShape(.rect(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.15), lineWidth: 0.5) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(card.link == nil)
        .help(card.title)
    }

    /// Slightly darkened, so white text stays readable on the brighter colours extensions send.
    private var color: Color {
        guard let hex = card.colorHex?.trimmingCharacters(in: ["#", " "]),
              hex.count == 6 || hex.count == 8, let value = UInt32(hex, radix: 16) else {
            return fallbackColor
        }
        func channel(_ shift: UInt32) -> Double { Double((value >> shift) & 0xFF) / 255 * 0.8 }
        return Color(red: channel(16), green: channel(8), blue: channel(0))
    }

    /// Goes by position, which card IDs start with, so neighbours never match.
    private var fallbackColor: Color {
        let hues = [0.42, 0.95, 0.62, 0.72, 0.54, 0.98, 0.17, 0.05, 0.13, 0.80]
        let position = card.id.split(separator: ":").first.flatMap { Int($0) } ?? 0
        return Color(hue: hues[position % hues.count], saturation: 0.72, brightness: 0.75)
    }
}

extension EchoCardKind {
    var symbol: String {
        switch self {
        case .album: "square.stack"
        case .artist: "music.mic"
        case .playlist: if #available(macOS 26, *) { "music.note.square.stack" } else { "music.note.list" }
        case .radio: "dot.radiowaves.left.and.right"
        case .category: "square.grid.2x2"
        default: "music.note"
        }
    }
}

private extension EchoMediaCard {
    var accessibilityName: String { [title, subtitle].compactMap(\.self).joined(separator: ", ") }
}
