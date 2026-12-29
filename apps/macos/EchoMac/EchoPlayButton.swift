import SwiftUI

/// Echo's own play button: its flower logo while paused, which twists into a rounded square to play.
/// The shapes, sizes and springs match MorphingProgressIconButton in the Compose app, but for a smaller square.
struct EchoPlayButton: View {
    @Environment(\.self) private var environment
    let isPlaying: Bool
    let isLoading: Bool
    /// From the cover. The accent colour stands in when there is none.
    let colors: CoverColors?
    let size: Double
    let action: () -> Void

    private var color: Color {
        ((environment.colorScheme == .dark ? colors?.dark : colors?.light) ?? .accentColor).showingWhite(in: environment)
    }

    var body: some View {
        Button(isPlaying ? "Pause" : "Play", action: action)
            .buttonStyle(EchoPlayButtonStyle(isPlaying: isPlaying, isLoading: isLoading, size: size))
            .foregroundStyle(color)
            .animation(.easeInOut(duration: 0.6), value: color)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            .accessibilityValue(isLoading ? "Loading" : "")
    }
}

private struct EchoPlayButtonStyle: ButtonStyle {
    let isPlaying: Bool
    let isLoading: Bool
    let size: Double

    func makeBody(configuration: Configuration) -> some View {
        EchoPlayMark(isPlaying: isPlaying, isLoading: isLoading, isPressed: configuration.isPressed)
            .frame(width: size, height: size)
            .contentShape(.circle)
    }
}

private struct EchoPlayMark: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let isPlaying: Bool
    let isLoading: Bool
    let isPressed: Bool

    @State private var stage: Double
    @State private var ring: Double
    @State private var isHovered = false

    init(isPlaying: Bool, isLoading: Bool, isPressed: Bool) {
        self.isPlaying = isPlaying
        self.isLoading = isLoading
        self.isPressed = isPressed
        _stage = State(initialValue: isPlaying ? 0 : 2)
        _ring = State(initialValue: isPlaying && !isLoading ? 0 : 1)
    }

    private var targetStage: Double { isPressed ? 1 : isPlaying ? 0 : 2 }
    private var targetRing: Double { isPlaying && !isLoading ? 0 : 1 }

    var body: some View {
        ZStack {
            GlassLook(shape: EchoRing(stage: stage, ring: ring)).opacity(isLoading ? 0.33 : 1)
            if isLoading {
                TimelineView(.animation) { context in
                    let arc = LoadingArc(at: context.date)
                    EchoRing(stage: stage, ring: ring, start: arc.start, sweep: arc.sweep)
                }
            }
            GlassLook(
                shape: EchoFill(stage: stage, ring: ring),
                // Has no notches, whose light would run inwards and cut the flower into petals.
                core: EchoFill(stage: min(stage, 1), ring: ring),
                clarity: 1 - min(max(stage, 0), 1)
            )
                .overlay {
                    ZStack {
                        PlaySymbol().opacity(isPlaying ? 0 : 1)
                        PauseSymbol().opacity(isPlaying ? 1 : 0)
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
                    .animation(reducesMotion ? nil : .echoFast, value: isPlaying)
                }
        }
        .brightness(isHovered ? 0.07 : 0)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .onChange(of: targetStage) { _, target in withAnimation(reducesMotion ? nil : .echoFast) { stage = target } }
        .onChange(of: targetRing) { _, target in withAnimation(reducesMotion ? nil : .echoDefault) { ring = target } }
    }
}

/// Coloured glass, drawn by hand: the button sits on real glass, which does not stack, and changes its shape.
private struct GlassLook<S: Shape>: View {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S
    /// What the light at the edge leaves clear. Nil for the ring, which is too thin for more than a rim.
    var core: S?
    /// From the frosted flower at 0 to the clear, deeper square at 1.
    var clarity = 0.0

    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 52
            shape
                // Light surroundings would only make the colour chalky.
                .fill(.foreground.opacity(0.92 + (colorScheme == .dark ? -0.14 : 0.06) * clarity))
                .overlay {
                    if let core {
                        frosted(core, unit: unit).opacity(1 - clarity)
                        clear(core, unit: unit).opacity(clarity)
                    }
                    rim(unit: unit)
                        // White would vanish next to a light bar, so there it runs just inside.
                        .scaleEffect(colorScheme == .dark ? 1 : 1 - 0.07 * clarity)
                }
                // Everything stays inside the shape.
                .clipShape(shape)
                .shadow(color: .black.opacity(0.22 + 0.06 * clarity), radius: (2.5 + clarity) * unit, y: (1.2 + 0.6 * clarity) * unit)
        }
    }

    @ViewBuilder private func frosted(_ core: S, unit: Double) -> some View {
        ZStack {
            // The sheen on top, and the light that gathers at the foot.
            shape.fill(LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.18), location: 0.05),
                    .init(color: .clear, location: 0.42),
                    .init(color: .black.opacity(0.10), location: 0.75),
                    .init(color: .white.opacity(0.08), location: 0.98),
                ],
                startPoint: .top, endPoint: .bottom
            ))
            // Thicker towards the edge, where glass bends the light.
            edge(core, color: .white.opacity(0.3), depth: 0.86, softness: 2 * unit)
        }
    }

    @ViewBuilder private func clear(_ core: S, unit: Double) -> some View {
        ZStack {
            // Light enters at the top left, and comes out brighter and in full colour at the far corner.
            shape.fill(LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.10), location: 0),
                    .init(color: .clear, location: 0.4),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            shape.fill(RadialGradient(
                stops: [.init(color: .white.opacity(0.30), location: 0), .init(color: .clear, location: 1)],
                center: UnitPoint(x: 0.78, y: 0.92), startRadius: 0, endRadius: 30 * unit
            ))
            .blendMode(.softLight)
            // The curved edge is darker where it turns away, then catches what is around it.
            edge(core, color: .black.opacity(0.20), depth: 0.88, softness: 1.6 * unit)
            edge(core, color: .white.opacity(0.42), depth: 0.945, softness: 0.7 * unit)
                .mask(LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.08),
                        .init(color: .black.opacity(0.15), location: 0.42),
                        .init(color: .black.opacity(0.15), location: 0.6),
                        .init(color: .black.opacity(0.85), location: 0.95),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
        }
    }

    private func edge(_ core: S, color: Color, depth: Double, softness: Double) -> some View {
        shape.fill(color)
            .overlay { core.fill(.black).scaleEffect(depth).blur(radius: softness).blendMode(.destinationOut) }
            .compositingGroup()
    }

    private func rim(unit: Double) -> some View {
        shape.stroke(
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.95), location: 0.1),
                    .init(color: .white.opacity(0.2), location: 0.45),
                    .init(color: .white.opacity(0.15), location: 0.6),
                    .init(color: .white.opacity(0.7), location: 0.92),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            style: StrokeStyle(lineWidth: core == nil ? 0.9 * unit : max(1.3 * unit, 1.9 * clarity), lineJoin: .round)
        )
    }
}

private extension Color {
    /// Darkens only the palest colours, which white symbols would get lost on.
    func showingWhite(in environment: EnvironmentValues) -> Color {
        let color = resolve(in: environment)
        let parts = [color.red, color.green, color.blue].map { min(max(Double($0), 0), 1) }
        var scale = 1.0
        func contrastWithWhite() -> Double {
            let linear = parts.map { pow($0 * scale, 2.2) }
            return 1.05 / (0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2] + 0.05)
        }
        while contrastWithWhite() < 2.3 { scale *= 0.97 }
        return Color(red: parts[0] * scale, green: parts[1] * scale, blue: parts[2] * scale)
    }
}

private extension Animation {
    /// Material's expressive springs, given as stiffness and damping ratio there.
    static let echoFast = interpolatingSpring(stiffness: 800, damping: 2 * 0.6 * 800.0.squareRoot())
    static let echoDefault = interpolatingSpring(stiffness: 380, damping: 2 * 0.8 * 380.0.squareRoot())
}

/// How far a loading ring has come. The timing is Material's circular progress indicator.
private struct LoadingArc {
    let start: Double
    let sweep: Double

    init(at date: Date) {
        let ease = UnitCurve.bezier(startControlPoint: .init(x: 0.4, y: 0), endControlPoint: .init(x: 0.2, y: 1))
        let time = (date.timeIntervalSinceReferenceDate * 1000).truncatingRemainder(dividingBy: 5400)
        var from = 1520 * time / 5400 - 20
        var to = 1520 * time / 5400
        for cycle in 0..<4 {
            let offset = 1350 * Double(cycle)
            to += 250 * ease.value(at: min(max((time - offset) / 667, 0), 1))
            from += 250 * ease.value(at: min(max((time - offset - 667) / 667, 0), 1))
        }
        start = (from / 360).truncatingRemainder(dividingBy: 1)
        sweep = (to - from) / 360
    }
}

// MARK: Shapes

/// Sizes of a 52-point button, which scale with it.
private enum Metrics {
    static let size = 52.0
    static let stroke = 3.5
    static let gap = 4.25
    static let symbol = 30.0
    /// The square, once the ring around it is gone. It covers as much as the whole flower, so they look the same size.
    static let square = 45.3

    /// How much of its full size the button takes up. Only the square is smaller, and never while it has its ring.
    static func scale(stage: Double, ring: Double) -> Double {
        let squareness = 1 - min(max(stage, 0), 1), bareness = 1 - min(max(ring, 0), 1)
        return 1 - (1 - square / size) * squareness * bareness
    }
}

/// The solid middle. It grows over the ring's place as the ring thins out.
private struct EchoFill: Shape {
    /// 0 is the square, 1 the circle it passes through or rests at while pressed, 2 the flower.
    var stage: Double
    var ring: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(stage, ring) }
        set { (stage, ring) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let inset = (Metrics.stroke + Metrics.gap) * size / Metrics.size * min(max(ring, 0), 1)
        return Contour.path(stage: stage, flower: .flower, in: rect, diameter: size * Metrics.scale(stage: stage, ring: ring) - 2 * inset)
    }
}

private struct EchoRing: Shape {
    var stage: Double
    var ring: Double
    /// The part to draw, as fractions of the whole ring.
    var start = 0.0
    var sweep = 1.0

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(stage, ring) }
        set { (stage, ring) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let width = Metrics.stroke * size / Metrics.size * min(max(ring, 0), 1)
        guard width > 0.01 else { return Path() }
        let whole = Contour.path(stage: stage, flower: .ringFlower, in: rect, diameter: size * Metrics.scale(stage: stage, ring: ring) - width)
        var drawn = whole
        if sweep < 1 {
            drawn = whole.trimmedPath(from: start, to: min(start + sweep, 1))
            if start + sweep > 1 { drawn.addPath(whole.trimmedPath(from: 0, to: start + sweep - 1)) }
        }
        // The line overlaps itself at the notches. As one outline, no edge runs across the ring there.
        return drawn.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)).normalized(eoFill: false)
    }
}

/// An outline as evenly turned points around the middle of a unit square, clockwise from the top.
private struct Contour {
    private static let count = 360
    let points: [CGPoint]

    // The outlines start 30 degrees apart, which is what makes the button twist as it changes.
    static let square = Contour(
        corners: [(0, 0), (1, 0), (1, 1), (0, 1)].map { .init(point: CGPoint(x: $0, y: $1), radius: 0.25) }, turnedBy: 0
    )
    static let circle = Contour(points: (0..<count).map { direction(Double($0) + 30, length: 0.5) })
    static let flower = Contour(leavesWithNotch: 0.4875, cornerAngle: 20)
    static let ringFlower = Contour(leavesWithNotch: 0.55, cornerAngle: 16)

    static func path(stage: Double, flower: Contour, in rect: CGRect, diameter: Double) -> Path {
        let stage = min(max(stage, 0), 2)
        let (from, to) = stage > 1 ? (circle, flower) : (square, circle)
        let progress = stage > 1 ? stage - 1 : stage
        return Path { path in
            path.addLines(zip(from.points, to.points).map { a, b in
                CGPoint(
                    x: rect.midX + (a.x + (b.x - a.x) * progress) * diameter,
                    y: rect.midY + (a.y + (b.y - a.y) * progress) * diameter
                )
            })
            path.closeSubpath()
        }
    }

    private struct Corner {
        let point: CGPoint
        let radius: Double
    }

    private init(points: [CGPoint]) { self.points = points }

    /// Six leaves, each with a sharp notch and two rounded corners.
    private init(leavesWithNotch notch: Double, cornerAngle: Double) {
        self.init(
            corners: (0..<6).flatMap { leaf in
                let angle = Double(leaf) * 60
                return [
                    Corner(point: Self.direction(angle, length: notch), radius: 0),
                    Corner(point: Self.direction(angle + cornerAngle, length: 0.66), radius: 0.4),
                    Corner(point: Self.direction(angle + 60 - cornerAngle, length: 0.66), radius: 0.4),
                ]
            },
            turnedBy: 60
        )
    }

    private init(corners: [Corner], turnedBy offset: Double) {
        let outline = Self.rounded(corners)
        let xs = outline.map(\.x), ys = outline.map(\.y)
        let middle = CGPoint(x: (xs.min()! + xs.max()!) / 2, y: (ys.min()! + ys.max()!) / 2)
        let scale = 1 / max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        let centred = outline.map { CGPoint(x: ($0.x - middle.x) * scale, y: ($0.y - middle.y) * scale) }
        points = (0..<Self.count).map { Self.crossing(of: centred, at: Double($0) + offset) }
    }

    private static func direction(_ degrees: Double, length: Double) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: sin(angle) * length, y: -cos(angle) * length)
    }

    /// Replaces each corner with an arc. Neighbours that both want the same edge share it.
    private static func rounded(_ corners: [Corner]) -> [CGPoint] {
        let count = corners.count
        func edge(_ index: Int, _ step: Int) -> (x: Double, y: Double, length: Double) {
            let a = corners[index].point, b = corners[(index + step + count) % count].point
            let length = hypot(b.x - a.x, b.y - a.y)
            return ((b.x - a.x) / length, (b.y - a.y) / length, length)
        }
        /// Half the angle inside the corner.
        func half(_ index: Int) -> Double {
            let a = edge(index, -1), b = edge(index, 1)
            return acos(min(max(a.x * b.x + a.y * b.y, -1), 1)) / 2
        }
        let wanted = corners.indices.map { corners[$0].radius / tan(half($0)) }
        return corners.indices.flatMap { index -> [CGPoint] in
            let corner = corners[index].point
            guard wanted[index] > 0 else { return [corner] }
            let cut = [-1, 1].map { step in
                let both = wanted[index] + wanted[(index + step + count) % count]
                return wanted[index] * min(edge(index, step).length / both, 1)
            }.min()!
            let before = edge(index, -1), after = edge(index, 1), half = half(index)
            let radius = cut * tan(half), reach = cut / cos(half)
            let bisector = (x: before.x + after.x, y: before.y + after.y)
            let length = hypot(bisector.x, bisector.y)
            let centre = CGPoint(x: corner.x + bisector.x / length * reach, y: corner.y + bisector.y / length * reach)
            let from = atan2(corner.y + before.y * cut - centre.y, corner.x + before.x * cut - centre.x)
            let to = atan2(corner.y + after.y * cut - centre.y, corner.x + after.x * cut - centre.x)
            let turn = remainder(to - from, 2 * .pi)
            return (0...32).map { step in
                let angle = from + turn * Double(step) / 32
                return CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius)
            }
        }
    }

    /// Where a ray from the middle leaves the outline.
    private static func crossing(of outline: [CGPoint], at degrees: Double) -> CGPoint {
        let ray = direction(degrees, length: 1)
        var distance = 0.0
        for index in outline.indices {
            let a = outline[index], b = outline[(index + 1) % outline.count]
            let edge = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let determinant = ray.x * edge.y - ray.y * edge.x
            guard abs(determinant) > 1e-12 else { continue }
            let along = (a.x * edge.y - a.y * edge.x) / determinant
            let position = (a.x * ray.y - a.y * ray.x) / determinant
            if along > 0, position >= -1e-9, position <= 1 + 1e-9 { distance = max(distance, along) }
        }
        return CGPoint(x: ray.x * distance, y: ray.y * distance)
    }
}

/// Echo's symbols, drawn in the middle of the button on Material's 960-unit grid.
private struct PlaySymbol: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: .init(x: 320, y: 687))
            path.addLine(to: .init(x: 320, y: 273))
            path.addQuadCurve(to: .init(x: 332, y: 244.5), control: .init(x: 320, y: 256))
            path.addQuadCurve(to: .init(x: 360, y: 233), control: .init(x: 344, y: 233))
            path.addQuadCurve(to: .init(x: 370.5, y: 234.5), control: .init(x: 365, y: 233))
            path.addQuadCurve(to: .init(x: 381, y: 239), control: .init(x: 376, y: 236))
            path.addLine(to: .init(x: 707, y: 446))
            path.addQuadCurve(to: .init(x: 720.5, y: 461), control: .init(x: 716, y: 452))
            path.addQuadCurve(to: .init(x: 725, y: 480), control: .init(x: 725, y: 470))
            path.addQuadCurve(to: .init(x: 720.5, y: 499), control: .init(x: 725, y: 490))
            path.addQuadCurve(to: .init(x: 707, y: 514), control: .init(x: 716, y: 508))
            path.addLine(to: .init(x: 381, y: 721))
            path.addQuadCurve(to: .init(x: 370.5, y: 725.5), control: .init(x: 376, y: 724))
            path.addQuadCurve(to: .init(x: 360, y: 727), control: .init(x: 365, y: 727))
            path.addQuadCurve(to: .init(x: 332, y: 715.5), control: .init(x: 344, y: 727))
            path.addQuadCurve(to: .init(x: 320, y: 687), control: .init(x: 320, y: 704))
            path.closeSubpath()
        }
        .onSymbolGrid(in: rect)
    }
}

private struct PauseSymbol: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in [240.0, 560] {
                path.addRoundedRect(
                    in: CGRect(x: x, y: 200, width: 160, height: 560), cornerSize: .init(width: 80, height: 80),
                    style: .circular
                )
            }
        }
        .onSymbolGrid(in: rect)
    }
}

private extension Path {
    func onSymbolGrid(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) * Metrics.symbol / Metrics.size / 960
        return applying(.init(translationX: rect.midX - 480 * scale, y: rect.midY - 480 * scale).scaledBy(x: scale, y: scale))
    }
}
