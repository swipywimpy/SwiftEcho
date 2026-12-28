import SwiftUI

/// Liquid Glass where the system has it, and a frosted material on macOS 14 and 15.
extension View {
    @ViewBuilder
    func glass(in shape: some Shape, isInteractive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.interactive(isInteractive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay { shape.stroke(.primary.opacity(0.12), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func glassButton(isProminent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if isProminent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if isProminent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// Content fades out under the toolbar instead of meeting a hard line.
    @ViewBuilder
    func softTopEdge() -> some View {
        if #available(macOS 26, *) {
            scrollEdgeEffectStyle(.soft, for: .top).toolbarBackground(.hidden, for: .windowToolbar)
        } else {
            self
        }
    }

    /// For pages that show a large title of their own. The window keeps its name.
    @ViewBuilder
    func hidesToolbarTitle() -> some View {
        if #available(macOS 15, *) { toolbar(removing: .title) } else { self }
    }
}
