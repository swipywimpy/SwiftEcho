import EchoKit
import SwiftUI

/// An album, artist or playlist.
struct MediaPageView: View {
    let page: MediaPageModel
    /// Shown until the page has loaded.
    let title: String

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let state = page.state {
                    if state.kind == .artist {
                        ArtistHeader(page: page, state: state)
                    } else {
                        ListHeader(page: page, state: state)
                    }
                    sections(state)
                }
            }
            .padding(.bottom, 24)
        }
        .softTopEdge()
        .background(alignment: .top) {
            if let state = page.state { Backdrop(state: state).ignoresSafeArea() }
        }
        .navigationTitle(page.state?.title ?? title)
        .hidesToolbarTitle()
        .toolbar { FilterField(feed: page.tracks, title: page.state?.title ?? title) }
    }

    @ViewBuilder private func sections(_ state: EchoMediaState) -> some View {
        if state.hasTracks, let tracks = page.tracks.state {
            FeedRows(
                feed: page.tracks,
                state: tracks,
                trackStyle: state.kind == .album ? .numbered(artist: state.artistNames) : .artwork
            )
        }
        if state.hasRelated, let related = page.related.state {
            if related.tabs.count > 1 {
                TabStrip(feed: page.related, state: related).padding(.top, 20).padding(.bottom, 10)
            }
            // Beside a track list, having nothing more to show needs no message.
            if !related.rows.isEmpty || !state.hasTracks {
                FeedRows(feed: page.related, state: related)
            }
        }
        if let error = state.errorTitle {
            LoadErrorView(
                title: "Couldn’t Load \(state.title)", error: error, signInExtensionId: state.signInExtensionId
            ) {
                page.refresh()
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// The artwork's colours, fading into the page behind the header.
private struct Backdrop: View {
    let state: EchoMediaState

    var body: some View {
        ArtworkImage(uri: state.artworkUri, headers: state.artworkHeaders, symbol: "", maxPixels: 96)
            .frame(height: 460)
            .blur(radius: 70, opaque: true)
            .saturation(1.2)
            .opacity(state.artworkUri == nil ? 0 : 0.45)
            .mask { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom) }
            .allowsHitTesting(false)
    }
}

private struct ListHeader: View {
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.fullPageWidth) private var fullPageWidth
    let page: MediaPageModel
    let state: EchoMediaState

    /// Goes by where the docked panel will end up, so the artwork changes size along with it instead of partway.
    private var isWide: Bool { fullPageWidth - navigation.dockedPanelWidth - pageMargin * 2 >= 640 }

    var body: some View {
        content(artworkSize: isWide ? 260 : 180)
            .padding(.horizontal, pageMargin)
            .padding(.top, 12)
            .padding(.bottom, 24)
    }

    private func content(artworkSize: Double) -> some View {
        HStack(alignment: .bottom, spacing: 28) {
            ArtworkImage(
                uri: state.artworkUri, headers: state.artworkHeaders, symbol: state.kind.symbol, maxPixels: 640
            )
            .frame(width: artworkSize, height: artworkSize)
            .clipShape(.rect(cornerRadius: 12))
            .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
            VStack(alignment: .leading, spacing: 5) {
                Text(state.title)
                    .font(.system(size: 28, weight: .bold))
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                byline
                Text([state.typeLabel, state.details].compactMap(\.self).joined(separator: " • "))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                if let about = state.about {
                    Description(title: state.title, text: about)
                        // Its words would slide over each other when the lines break anew. This way only the block moves.
                        .transaction { $0.animation = nil }
                        .geometryGroup()
                        .padding(.top, 6)
                }
                PageActions(page: page, state: state).padding(.top, 14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var byline: some View {
        if !state.artists.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(state.artists.prefix(3).enumerated()), id: \.offset) { index, artist in
                    if index > 0 { Text(", ").foregroundStyle(.tint) }
                    Button(artist.title) { navigation.open(artist) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                }
            }
            .font(.title2)
            .lineLimit(1)
        } else if let subtitle = state.subtitle {
            Text(subtitle).font(.title2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

private struct ArtistHeader: View {
    let page: MediaPageModel
    let state: EchoMediaState

    var body: some View {
        Group {
            if state.bannerUri == nil {
                VStack(spacing: 14) {
                    ArtworkImage(
                        uri: state.artworkUri, headers: state.artworkHeaders, symbol: "music.mic", maxPixels: 500
                    )
                    .frame(width: 190, height: 190)
                    .clipShape(.circle)
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
                    name
                    details
                    PageActions(page: page, state: state)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, pageMargin)
                .padding(.top, 12)
            } else {
                ArtworkImage(
                    uri: state.bannerUri, headers: state.bannerHeaders, symbol: "music.mic", maxPixels: 2000
                )
                .frame(height: 400)
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 10) {
                        name
                        PageActions(page: page, state: state)
                    }
                    .padding(pageMargin)
                    .environment(\.colorScheme, .dark)
                }
                // Reaches up behind the toolbar.
                .padding(.top, -52)
            }
        }
        .padding(.bottom, 12)
        if let about = state.about {
            Description(title: state.title, text: about)
                .padding(.horizontal, pageMargin)
                .padding(.bottom, 8)
        }
    }

    private var name: some View {
        Text(state.title)
            .font(.system(size: 40, weight: .bold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var details: some View {
        if let text = state.details ?? state.subtitle {
            Text(text).foregroundStyle(.secondary)
        }
    }
}

private struct PageActions: View {
    let page: MediaPageModel
    let state: EchoMediaState

    var body: some View {
        HStack(spacing: 10) {
            Button { page.play(shuffle: false) } label: {
                Label("Play", systemImage: "play.fill").frame(minWidth: 70)
            }
            .glassButton(isProminent: true)
            Button { page.play(shuffle: true) } label: {
                Label("Shuffle", systemImage: "shuffle").frame(minWidth: 70)
            }
            .glassButton()
            if state.canFollow {
                Button(state.isFollowing ? "Following" : "Follow") { page.toggleFollow() }.glassButton()
            }
            if state.canSave {
                iconButton(
                    state.isSaved ? "Remove from Library" : "Add to Library",
                    state.isSaved ? "checkmark" : "plus"
                ) { page.toggleSave() }
            }
            if state.canLike {
                iconButton(state.isLiked ? "Unlike" : "Like", state.isLiked ? "heart.fill" : "heart") {
                    page.toggleLike()
                }
            }
            if state.canStartRadio || state.canShare {
                Menu {
                    if state.canStartRadio {
                        Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") { page.startRadio() }
                    }
                    if state.canShare {
                        Button("Copy Link", systemImage: "link") { page.copyLink() }
                    }
                } label: {
                    // Menus ignore the control size, so match the buttons beside it.
                    Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(height: 16)
                }
                .menuIndicator(.hidden)
                .menuStyle(.button)
                .glassButton()
                .fixedSize()
            }
        }
        .controlSize(.large)
        .fixedSize()
    }

    private func iconButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .glassButton()
            .help(title)
    }
}

/// A few lines of text. Clicking shows the rest.
private struct Description: View {
    let title: String
    let text: String
    @State private var isExpanded = false

    /// Extensions may send Markdown.
    private var formatted: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    var body: some View {
        Button { isExpanded = true } label: {
            Text(formatted)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.secondary)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 620, alignment: .leading)
        .popover(isPresented: $isExpanded) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    Text(formatted).textSelection(.enabled)
                }
                .padding(20)
            }
            .frame(width: 420)
            .frame(maxHeight: 460)
        }
    }
}

extension EchoMediaState {
    var artistNames: String { artists.map(\.title).joined(separator: ", ") }
}
