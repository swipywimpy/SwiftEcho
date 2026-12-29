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

/// The panel along the right edge of the window, beside the pages and as tall as the window.
/// Not `inspector`, whose slide stops short whenever anything else updates meanwhile.
struct DockedPanel: View {
    static let width = 256.0
    @Environment(\.colorScheme) private var colorScheme
    /// Nil while closed.
    let kind: PanelKind?
    /// Whether it has slid in from past the edge, which must come after `kind`: new content would not slide along.
    let isOpen: Bool
    /// Stays in view while the panel slides shut.
    @State private var lastKind: PanelKind?

    var body: some View {
        ZStack {
            SidebarMaterial()
            // The material alone comes out greyer than the sidebar.
            colorScheme == .dark ? Color.black.opacity(0.35) : Color.white.opacity(0.5)
            if let shown = kind ?? lastKind {
                SidePanel(kind: shown)
                    // Lyrics fade out at the top of the window. The queue's header sits below the toolbar.
                    .padding(.top, shown == .queue ? 44 : 0)
                    .transition(.identity)
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .leading) { Rectangle().fill(.separator).frame(width: 1) }
        .ignoresSafeArea()
        .offset(x: isOpen ? 0 : Self.width)
        .accessibilityHidden(!isOpen)
        .task(id: kind) {
            if kind == nil { try? await Task.sleep(for: .seconds(0.6)) }
            if !Task.isCancelled { lastKind = kind }
        }
    }
}

/// The same backing as the sidebar's.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Goes last in a page's toolbar, which spans the window, to keep the page's controls off the panel.
struct DockedPanelGap: ToolbarContent {
    @Environment(NavigationModel.self) private var navigation

    var body: some ToolbarContent {
        // Under the full player, an empty item still keeps the toolbar's height, and the window's buttons in place.
        if navigation.showsDockedPanel || navigation.showsPlayer || navigation.hasToolbarGap {
            if #available(macOS 26, *) {
                ToolbarItem(placement: .primaryAction) { Gap() }.sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .primaryAction) { Gap() }
            }
        }
    }

    private struct Gap: View {
        @Environment(NavigationModel.self) private var navigation

        var body: some View {
            Color.clear
                .frame(width: navigation.toolbarGap > 0 ? navigation.toolbarGap + 4 : 1, height: 34)
                .accessibilityHidden(true)
        }
    }
}

/// Opens a panel, or closes it when it is the one showing.
struct PanelButton: View {
    @Environment(NavigationModel.self) private var navigation
    let kind: PanelKind
    /// Fills the button with white while its panel is open, for the full player. The accent colour can vanish
    /// against its artwork, so only the mini player uses that.
    var lightsUp = false

    private var isOn: Bool { navigation.panel == kind }
    private var isLit: Bool { lightsUp && isOn }
    private var symbol: String {
        switch kind {
        case .lyrics: isOn ? "quote.bubble.fill" : "quote.bubble"
        case .queue: "list.bullet"
        }
    }

    var body: some View {
        Button(kind == .lyrics ? "Lyrics" : "Queue", systemImage: symbol) {
            navigation.toggle(kind)
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 15))
        .buttonStyle(PlayerButtonStyle(isOn: isOn, isLit: isLit, isTinted: isOn && !isLit))
        .animation(.easeOut(duration: 0.2), value: isLit)
        // Without this, a clicked button jumps to where the controls are sliding, as clicks turn its animations off.
        .geometryGroup()
        .help(kind == .lyrics ? "Lyrics" : "Queue")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
