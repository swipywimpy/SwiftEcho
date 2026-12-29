import EchoKit
import SwiftUI

/// A feed item its extension draws itself.
struct ExtensionCanvas: View {
    @Environment(NavigationModel.self) private var navigation
    @Environment(\.colorScheme) private var colorScheme
    let feed: FeedModel
    let row: EchoFeedRow
    @State private var height = 1.0

    var body: some View {
        CanvasView(
            feed: feed, row: row, isDark: colorScheme == .dark, height: $height,
            openMedia: { navigation.open($0) }, openFeed: { navigation.open($0) }
        )
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .padding(.top, 12)
    }
}

private struct CanvasView: NSViewRepresentable {
    let feed: FeedModel
    let row: EchoFeedRow
    let isDark: Bool
    @Binding var height: Double
    let openMedia: (EchoMediaLink) -> Void
    let openFeed: (EchoFeedLink) -> Void

    func makeNSView(context: Context) -> CanvasNSView {
        let view = CanvasNSView()
        view.onHeight = { height = $0 }
        view.canvas = feed.canvas(
            row, onHeight: { [weak view] in view?.wantsHeight($0) }, onChange: { [weak view] in view?.wantsFrame() },
            openMedia: openMedia, openFeed: openFeed
        )
        return view
    }

    func updateNSView(_ view: CanvasNSView, context: Context) {
        view.isDark = isDark
        if context.coordinator.row !== row {
            context.coordinator.row = row
            view.canvas?.update(row: row)
        }
    }

    static func dismantleNSView(_ view: CanvasNSView, coordinator: Coordinator) { view.close() }

    func makeCoordinator() -> Coordinator { Coordinator(row) }

    @MainActor
    final class Coordinator {
        var row: EchoFeedRow
        init(_ row: EchoFeedRow) { self.row = row }
    }
}

/// Shows what an `EchoCanvas` draws and hands it the pointer. It only draws while something changes.
final class CanvasNSView: NSView {
    var canvas: EchoCanvas?
    var onHeight: ((Double) -> Void)?
    var isDark = false { didSet { if isDark != oldValue { updateLook() } } }

    private var bitmap: CGContext?
    private var link: CADisplayLink?
    private var isPressed = false

    override var isFlipped: Bool { true }
    private var scale: Double { Double(window?.backingScaleFactor ?? 2) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .topLeft
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func close() {
        link?.invalidate()
        link = nil
        canvas?.close()
        canvas = nil
    }

    // MARK: Drawing

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = displayLink(target: self, selector: #selector(drawFrame))
        link.add(to: .main, forMode: .common)
        self.link = link
        updateLook()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        updateLook()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateLook()
    }

    func wantsFrame() { link?.isPaused = false }

    /// The canvas reports this in the middle of its layout, which SwiftUI's own may not interrupt.
    func wantsHeight(_ pixels: Int32) {
        let height = max(Double(pixels) / scale, 1)
        DispatchQueue.main.async { [weak self] in self?.onHeight?(height) }
    }

    private func updateLook() {
        guard let canvas, window != nil else { return }
        let width = Int((bounds.width * scale).rounded()), height = Int((bounds.height * scale).rounded())
        guard width > 0, height > 0 else { return }
        if bitmap?.width != width || bitmap?.height != height {
            bitmap = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
        }
        layer?.contentsScale = scale
        canvas.setLook(width: Int32(width), height: Int32(height), scale: scale, isDark: isDark)
        // At once, because a covered window gets no frames, and a resized one would show the old picture stretched.
        draw(at: CACurrentMediaTime())
    }

    @objc private func drawFrame(_ link: CADisplayLink) {
        draw(at: link.targetTimestamp)
    }

    private func draw(at time: CFTimeInterval) {
        guard let canvas, let bitmap, let pixels = bitmap.data else { return }
        // Before drawing, which may ask for the next frame.
        link?.isPaused = true
        canvas.draw(
            pixels: pixels, width: Int32(bitmap.width), height: Int32(bitmap.height),
            rowBytes: Int32(bitmap.bytesPerRow), nanoseconds: Int64(time * 1_000_000_000)
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = bitmap.makeImage()
        CATransaction.commit()
        if canvas.needsFrame { wantsFrame() }
    }

    // MARK: Pointer

    private func send(_ kind: EchoPointerEvent, _ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        canvas?.send(event: kind, x: point.x * scale, y: point.y * scale, isPressed: isPressed)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { send(.enter, event) }
    override func mouseExited(with event: NSEvent) { send(.exit, event) }
    override func mouseMoved(with event: NSEvent) { send(.move, event) }
    override func mouseDragged(with event: NSEvent) { send(.move, event) }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        send(.press, event)
    }

    override func mouseUp(with event: NSEvent) {
        isPressed = false
        send(.lift, event)
    }

    /// Up and down scrolls the page. Only sideways is the extension's.
    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return super.scrollWheel(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        canvas?.scroll(x: point.x * scale, y: point.y * scale, deltaX: -event.scrollingDeltaX / 10, deltaY: 0)
    }
}
