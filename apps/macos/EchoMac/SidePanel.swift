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
    let kind: PanelKind

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        SidePanel(kind: kind)
            .frame(width: 330)
            .frame(maxHeight: .infinity)
            .background {
                shape.fill(.ultraThickMaterial)
                shape.fill(.black.opacity(0.25))
            }
            .clipShape(shape)
            .overlay { shape.stroke(.white.opacity(0.12), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
            .environment(\.colorScheme, .dark)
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

struct PanelHeader<Actions: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            actions
        }
        .padding(.horizontal, 18)
        .frame(height: 50)
    }
}
