import EchoKit
import SwiftUI

enum PanelKind {
    case lyrics, queue
}

/// Lyrics or the queue. Beside the full player it has no background of its own.
struct SidePanel: View {
    let kind: PanelKind

    var body: some View {
        switch kind {
        case .lyrics: LyricsView()
        case .queue: QueueView()
        }
    }
}

/// The panel that floats over the pages, above the player bar.
struct FloatingPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: PanelKind

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        let isDark = colorScheme == .dark
        SidePanel(kind: kind)
            .frame(width: 330)
            .frame(maxHeight: .infinity)
            .background {
                shape.fill(.ultraThickMaterial)
                shape.fill(isDark ? .black.opacity(0.25) : .white.opacity(0.5))
            }
            .clipShape(shape)
            .overlay { shape.stroke(.primary.opacity(0.12), lineWidth: 0.5) }
            .shadow(color: .black.opacity(isDark ? 0.35 : 0.18), radius: 24, y: 8)
    }
}

/// Opens a panel, or closes it when it is the one showing.
struct PanelButton: View {
    @Environment(NavigationModel.self) private var navigation
    let kind: PanelKind

    private var isOn: Bool { navigation.panel == kind }

    var body: some View {
        Button(kind == .lyrics ? "Lyrics" : "Queue", systemImage: kind == .lyrics ? "quote.bubble" : "list.bullet") {
            navigation.toggle(kind)
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 15))
        .buttonStyle(PlayerButtonStyle(isOn: isOn))
        .help(kind == .lyrics ? "Lyrics" : "Queue")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
