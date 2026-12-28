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

    /// The see-through kind, for controls over artwork. The dimming keeps them readable.
    func clearGlass(in shape: some Shape) -> some View { modifier(ClearGlass(shape: shape)) }

    /// Blurred and a little darkened, so white text stays readable over any artwork.
    @ViewBuilder
    func darkGlass(in shape: some Shape) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
                // Glass brightens itself over light artwork, so this holds it to a readable grey.
                .background(.black.opacity(0.32), in: shape)
        } else {
            background { shape.fill(.ultraThinMaterial).overlay { shape.fill(.black.opacity(0.4)) } }
                .overlay { shape.stroke(.white.opacity(0.12), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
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
            // The system's own fade goes away with the toolbar background, which draws a line.
            toolbarBackground(.hidden, for: .windowToolbar)
                .fadesTop(over: 64, from: 0.35)
        } else {
            self
        }
    }

    func fadesTop(over height: Double, from start: Double = 0) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(
                    stops: [.init(color: .clear, location: start), .init(color: .black, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: height)
                Color.black
            }
            .ignoresSafeArea()
        }
    }

    /// For panels, whose content has no toolbar to scroll under.
    func fadesEdges(top: Double, bottom: Double) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: top)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: bottom)
            }
        }
    }

    /// For pages that show a large title of their own. The window keeps its name.
    @ViewBuilder
    func hidesToolbarTitle() -> some View {
        if #available(macOS 15, *) { toolbar(removing: .title) } else { self }
    }
}

private struct ClearGlass<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .glassEffect(.clear.interactive(), in: shape)
                .background((colorScheme == .dark ? Color.black : .white).opacity(0.12), in: shape)
        } else {
            content.glass(in: shape)
        }
    }
}
