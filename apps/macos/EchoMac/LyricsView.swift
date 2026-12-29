import EchoKit
import SwiftUI

struct LyricsView: View {
    @Environment(PlayerModel.self) private var player

    private var state: EchoLyricsState? { player.lyrics }

    var body: some View {
        Group {
            if let state, !state.lines.isEmpty {
                GeometryReader { proxy in
                    LyricLines(state: state, fontSize: min(max(proxy.size.width * 0.07, 22), 38))
                }
                .id(state.selectedKey)
                .overlay(alignment: .topTrailing) { if state.choices.count > 1 { sourceMenu(state).padding(10) } }
            } else if state?.isLoading == true {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("No Lyrics", systemImage: "quote.bubble")
                } description: {
                    Text("None of your extensions have lyrics for this song.")
                } actions: {
                    Button("Add Extension…") { player.isChoosingExtension = true }.glassButton()
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { player.startLyrics() }
        .onDisappear { player.stopLyrics() }
    }

    private func sourceMenu(_ state: EchoLyricsState) -> some View {
        Menu("Choose Lyrics", systemImage: "text.badge.checkmark") {
            Picker("Lyrics", selection: Binding(
                get: { state.selectedKey ?? "" }, set: { player.selectLyrics($0) }
            )) {
                ForEach(state.choices, id: \.key) { Text("\($0.title) — \($0.source), \($0.subtitle)").tag($0.key) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PlayerButtonStyle())
        .fixedSize()
        .glass(in: .circle)
        .help("Choose Lyrics")
    }
}

private struct LyricLines: View {
    @Environment(PlayerModel.self) private var player
    let state: EchoLyricsState
    let fontSize: Double
    /// Scrolling by hand pauses following for a while, and clears the blur so the lines can be read.
    @State private var isBrowsing = false
    @State private var resume: Task<Void, Never>?

    private var activeIndex: Int? {
        guard state.isTimed else { return nil }
        // A little early, so the line has arrived by the time it is sung.
        return state.lines.lastIndex { $0.startMs <= player.positionMs + state.offsetMs + 150 }
    }

    var body: some View {
        let active = activeIndex
        GeometryReader { proxy in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: fontSize * (state.isTimed ? 1.25 : 0.5)) {
                        ForEach(state.lines.indices, id: \.self) { index in
                            line(index, active: active).id(index)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 48)
                    // Lets the last line scroll up to where the others are sung.
                    .padding(.bottom, state.isTimed ? proxy.size.height * 0.7 : 80)
                }
                .scrollIndicators(.never)
                .modifier(HandScrolling { browsed() })
                .onAppear { if let active { reader.scrollTo(active, anchor: Self.anchor) } }
                .onChange(of: active) { _, active in
                    guard let active, !isBrowsing else { return }
                    withAnimation(.spring(duration: 0.7, bounce: 0.12)) { reader.scrollTo(active, anchor: Self.anchor) }
                }
            }
        }
        .fadesEdges(top: 48, bottom: 90)
    }

    private static let anchor = UnitPoint(x: 0.5, y: 0.28)

    private func browsed() {
        isBrowsing = true
        resume?.cancel()
        resume = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { isBrowsing = false }
        }
    }

    @ViewBuilder private func line(_ index: Int, active: Int?) -> some View {
        let line = state.lines[index]
        if state.isTimed {
            // Before the first line starts, the first one counts as next.
            let distance = index - (active ?? -1)
            Button {
                isBrowsing = false
                player.seek(toMs: max(0, line.startMs - state.offsetMs))
            } label: {
                VStack(alignment: line.isTrailing ? .trailing : .leading, spacing: 4) {
                    Group {
                        if line.words.isEmpty {
                            Text(line.text.isEmpty ? "♪" : line.text).opacity(distance == 0 ? 1 : 0.45)
                        } else {
                            SungText(words: line.words, offsetMs: state.offsetMs, distance: distance)
                        }
                    }
                    .font(.system(size: fontSize, weight: .bold))
                    if let vocals = line.backgroundVocals {
                        Text(vocals).font(.system(size: fontSize * 0.65, weight: .semibold))
                            .opacity(distance == 0 ? 0.8 : 0.4)
                    }
                    if let translation = line.translation {
                        Text(translation).font(.system(size: fontSize * 0.6, weight: .medium))
                            .opacity(distance == 0 ? 0.8 : 0.4)
                    }
                }
                .multilineTextAlignment(line.isTrailing ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: line.isTrailing ? .trailing : .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(distance < 0 && !line.words.isEmpty ? 0.45 : 1)
            .blur(radius: isBrowsing ? 0 : blur(at: distance))
            .animation(.easeInOut(duration: 0.45), value: distance)
            .animation(.easeInOut(duration: 0.3), value: isBrowsing)
            .accessibilityAddTraits(distance == 0 ? .isSelected : [])
        } else {
            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(size: fontSize * 0.75, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    /// Lines soften the further they are from the one being sung.
    private func blur(at distance: Int) -> Double {
        distance == 0 ? 0 : min(0.6 + Double(abs(distance)) * 0.9, 4.5) * fontSize / 38
    }
}

/// A line timed word by word, which fills with light from left to right as it is sung.
private struct SungText: View {
    @Environment(PlayerModel.self) private var player
    let words: [EchoLyricWord]
    let offsetMs: Double
    /// Lines from the one being sung. Negative once this one is over.
    let distance: Int

    var body: some View {
        TimelineView(.animation(paused: distance != 0 || !player.isPlaying)) { context in
            let position = distance == 0
                ? player.position(at: context.date) + offsetMs
                : distance < 0 ? .infinity : -.infinity
            if #available(macOS 15, *) {
                words.reduce(Text("")) { text, word in
                    text + Text(word.text).customAttribute(SungWord(startMs: word.startMs, endMs: word.endMs))
                }
                .textRenderer(SungTextRenderer(position: position, isActive: distance == 0))
            } else {
                words.reduce(Text("")) { text, word in
                    text + Text(word.text).foregroundStyle(.primary.opacity(word.startMs <= position ? 1 : 0.45))
                }
            }
        }
    }
}

@available(macOS 15, *)
private struct SungWord: TextAttribute {
    let startMs: Double
    let endMs: Double
}

@available(macOS 15, *)
private struct SungTextRenderer: TextRenderer {
    let position: Double
    let isActive: Bool

    /// Room for the glow, which would otherwise be cut off.
    var displayPadding: EdgeInsets { EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let word = run[SungWord.self] else {
                    context.draw(run)
                    continue
                }
                draw(run, progress: progress(of: word), glow: glow(of: word), in: context)
            }
        }
    }

    private func progress(of word: SungWord) -> Double {
        let length = max(word.endMs - word.startMs, 80)
        return min(max((position - word.startMs) / length, 0), 1)
    }

    /// Rises with the word and lingers briefly after it.
    private func glow(of word: SungWord) -> Double {
        guard isActive, position > word.startMs else { return 0 }
        let rise = min((position - word.startMs) / 250, 1)
        let fall = max(0, 1 - max(position - word.endMs, 0) / 600)
        return rise * fall
    }

    private func draw(_ run: Text.Layout.Run, progress: Double, glow: Double, in context: GraphicsContext) {
        var context = context
        let bounds = run.typographicBounds.rect
        // Sung words sit very slightly higher.
        let lift = isActive ? bounds.height * 0.035 * (1 - pow(1 - progress, 2)) : 0
        context.translateBy(x: 0, y: -lift)

        var unsung = context
        unsung.opacity = 0.45
        unsung.draw(run)
        guard progress > 0 else { return }

        var sung = context
        if progress < 1 {
            // A soft edge travels across the word, starting and ending just outside it.
            let softness = min(bounds.height * 0.7, max(bounds.width, 1))
            let edge = bounds.minX - softness + (bounds.width + softness) * progress
            sung.clipToLayer { layer in
                layer.fill(
                    Path(bounds.insetBy(dx: -14, dy: -14)),
                    with: .linearGradient(
                        Gradient(colors: [.white, .white.opacity(0)]),
                        startPoint: CGPoint(x: edge, y: 0),
                        endPoint: CGPoint(x: edge + softness, y: 0)
                    )
                )
            }
        }
        if glow > 0 {
            // Dark text has no light to give off, so it gets a faint shade instead.
            let color: Color = context.environment.colorScheme == .dark ? .white.opacity(0.55) : .black.opacity(0.2)
            sung.addFilter(.shadow(color: color.opacity(glow), radius: bounds.height * 0.16))
        }
        sung.draw(run)
    }
}

/// Tells scrolling by hand from scrolling to the current line. Only macOS 15 and later can.
private struct HandScrolling: ViewModifier {
    let onScroll: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .decelerating || phase == .tracking { onScroll() }
            }
        } else {
            content
        }
    }
}
