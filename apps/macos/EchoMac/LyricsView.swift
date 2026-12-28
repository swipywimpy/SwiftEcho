import EchoKit
import SwiftUI

struct LyricsView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(NavigationModel.self) private var navigation

    private var state: EchoLyricsState? { player.lyrics }
    /// Larger beside the full player.
    private var fontSize: Double { navigation.showsPlayer ? 28 : 21 }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Lyrics") { if let state, state.choices.count > 1 { sourceMenu(state) } }
            if let state, !state.lines.isEmpty {
                LyricLines(state: state, fontSize: fontSize)
                    .id(state.selectedKey)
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
        .help("Choose Lyrics")
    }
}

private struct LyricLines: View {
    @Environment(PlayerModel.self) private var player
    let state: EchoLyricsState
    let fontSize: Double
    /// Scrolling by hand pauses following for a while.
    @State private var isBrowsing = false
    @State private var resume: Task<Void, Never>?

    private var position: Double { player.positionMs + state.offsetMs }

    private var activeIndex: Int? {
        guard state.isTimed else { return nil }
        // A little early, so the line is lit by the time it is sung.
        return state.lines.lastIndex { $0.startMs <= position + 150 }
    }

    var body: some View {
        let active = activeIndex
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: fontSize * 0.75) {
                    ForEach(state.lines.indices, id: \.self) { index in
                        line(index, active: active).id(index)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, state.isTimed ? 260 : 40)
            }
            .scrollIndicators(.never)
            .modifier(HandScrolling { browsed() })
            .onAppear { if let active { reader.scrollTo(active, anchor: Self.anchor) } }
            .onChange(of: active) { _, active in
                guard let active, !isBrowsing else { return }
                withAnimation(.smooth(duration: 0.5)) { reader.scrollTo(active, anchor: Self.anchor) }
            }
        }
        .fadesTop(over: 18)
    }

    private static let anchor = UnitPoint(x: 0.5, y: 0.25)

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
            let isActive = index == active
            Button {
                isBrowsing = false
                player.seek(toMs: max(0, line.startMs - state.offsetMs))
            } label: {
                VStack(alignment: line.isTrailing ? .trailing : .leading, spacing: 4) {
                    text(line, isActive: isActive).font(.system(size: fontSize, weight: .bold))
                    if let vocals = line.backgroundVocals {
                        Text(vocals).font(.system(size: fontSize * 0.65, weight: .semibold)).opacity(0.8)
                    }
                    if let translation = line.translation {
                        Text(translation).font(.system(size: fontSize * 0.6, weight: .medium)).opacity(0.8)
                    }
                }
                .multilineTextAlignment(line.isTrailing ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: line.isTrailing ? .trailing : .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(isActive ? 1 : isBrowsing ? 0.6 : 0.35)
            .blur(radius: isActive || isBrowsing ? 0 : 0.8)
            .animation(.easeInOut(duration: 0.3), value: isActive)
            .animation(.easeInOut(duration: 0.3), value: isBrowsing)
            .accessibilityAddTraits(isActive ? .isSelected : [])
        } else {
            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(size: fontSize * 0.75, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    /// Words light up as they are sung, where the timing is that fine.
    private func text(_ line: EchoLyricLine, isActive: Bool) -> Text {
        guard isActive, !line.words.isEmpty else { return Text(line.text.isEmpty ? "♪" : line.text) }
        return line.words.reduce(Text("")) { text, word in
            text + Text(word.text).foregroundStyle(.primary.opacity(word.startMs <= position + 100 ? 1 : 0.45))
        }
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
