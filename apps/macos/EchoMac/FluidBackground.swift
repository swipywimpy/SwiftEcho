import EchoKit
import Metal
import QuartzCore
import SwiftUI

/// Echo's drifting bands of light in the colours of the cover, which swell with the beat.
struct FluidBackground: View {
    /// Nil shows a still picture.
    let motion: EchoFluid?
    let colors: EchoFluidColors
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        FluidSurface(motion: motion, colors: colors, isMoving: motion != nil && !reducesMotion)
            .overlay {
                if let grain = FilmGrain.tile {
                    // One grain to a pixel.
                    Image(decorative: grain, scale: displayScale).resizable(resizingMode: .tile).opacity(0.44)
                }
            }
            .overlay(Color(argb: colors.scrim).opacity(0.4))
            .allowsHitTesting(false)
    }
}

private struct FluidSurface: NSViewRepresentable {
    let motion: EchoFluid?
    let colors: EchoFluidColors
    let isMoving: Bool

    func makeCoordinator() -> FluidRenderer { FluidRenderer(motion: motion) }

    func makeNSView(context: Context) -> MetalBackdropView { MetalBackdropView(renderer: context.coordinator) }

    func updateNSView(_ view: MetalBackdropView, context: Context) {
        context.coordinator.show(colors)
        view.isMoving = isMoving
        view.redraw()
    }

    static func dismantleNSView(_ view: MetalBackdropView, coordinator: FluidRenderer) { view.isMoving = false }
}

/// Draws the frames of a `MetalBackdropView`.
@MainActor
protocol BackdropRenderer: AnyObject {
    var device: (any MTLDevice)? { get }
    func draw(in layer: CAMetalLayer, isMoving: Bool)
    /// Nothing moves or can be seen for now.
    func rest()
}

final class MetalBackdropView: NSView {
    private let renderer: any BackdropRenderer
    private let maximumFrameRate: Float
    private let metalLayer = CAMetalLayer()
    /// Runs only while the view can be seen.
    private var link: CADisplayLink?
    private var observer: (any NSObjectProtocol)?

    var isMoving = false {
        didSet {
            link?.isPaused = !isMoving
            if !isMoving { renderer.rest() }
        }
    }

    init(renderer: any BackdropRenderer, maximumFrameRate: Float = 60) {
        self.renderer = renderer
        self.maximumFrameRate = maximumFrameRate
        super.init(frame: .zero)
        metalLayer.device = renderer.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.isOpaque = true
        layer = metalLayer
        wantsLayer = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        guard let window else { return renderer.rest() }
        link = displayLink(target: self, selector: #selector(step))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: maximumFrameRate, preferred: maximumFrameRate)
        link?.isPaused = !isMoving
        link?.add(to: .main, forMode: .common)
        // The next frame starts it again.
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.window?.occlusionState.contains(.visible) != true { self?.renderer.rest() }
            }
        }
        resize()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        resize()
    }

    private func resize() {
        // Backdrops are soft, so a third of the pixels is enough. The layer scales them up smoothly.
        let scale = (window?.backingScaleFactor ?? 2) / 3
        func pixels(_ length: Double) -> Double { min(max((length * scale).rounded(.down), 1), 780) }
        metalLayer.drawableSize = CGSize(width: pixels(bounds.width), height: pixels(bounds.height))
        redraw()
    }

    /// For changes while nothing moves.
    func redraw() { if !isMoving, window != nil { renderer.draw(in: metalLayer, isMoving: false) } }

    @objc private func step() { renderer.draw(in: metalLayer, isMoving: true) }
}

@MainActor
private final class FluidRenderer: BackdropRenderer {
    let device = MTLCreateSystemDefaultDevice()
    private let motion: EchoFluid?
    private lazy var queue = device?.makeCommandQueue()
    private var values = FluidRenderer.stillValues
    private var isListening = false
    private var lastFrame: CFTimeInterval?

    private var colors: EchoFluidColors?
    private var from: [Float] = []
    private var target: [Float] = []
    private var changed: CFTimeInterval = 0
    private var oldArtwork: (any MTLTexture)?
    private var artwork: (any MTLTexture)?

    init(motion: EchoFluid?) { self.motion = motion }

    /// Any moment of the movement will do. This one shows the bands well in a small picture.
    private static let stillValues: [Float] = {
        var values = [Float](repeating: 0, count: Int(EchoFluid.companion.VALUE_COUNT))
        values.replaceSubrange(4..<12, with: [0.6, 1.3, 2.4, 3.9, 1.7, 2.1, 3.2, 0.7])
        values.replaceSubrange(14..<20, with: [0.32, 0.42, 0, 0.68, 0.62, 0])
        return values
    }()

    func rest() {
        guard isListening else { return }
        isListening = false
        lastFrame = nil
        motion?.stop()
    }

    /// Fades over from the colours before.
    func show(_ colors: EchoFluidColors) {
        guard colors != self.colors else { return }
        let isFirst = self.colors == nil
        let now = CACurrentMediaTime()
        from = isFirst ? [] : material(at: now)
        self.colors = colors
        target = (colors.material as Data).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        if isFirst { from = target }
        oldArtwork = artwork
        artwork = texture(colors)
        if isFirst { oldArtwork = artwork }
        // A still picture has no frames to fade over.
        changed = isFirst || !isListening ? 0 : now
    }

    private func fade(at time: CFTimeInterval) -> Float { Float(min(max((time - changed) / 0.6, 0), 1)) }

    private func material(at time: CFTimeInterval) -> [Float] {
        let fade = fade(at: time)
        return zip(from, target).map { $0 + ($1 - $0) * fade }
    }

    private func texture(_ colors: EchoFluidColors) -> (any MTLTexture)? {
        let width = max(Int(colors.artworkWidth), 1), height = max(Int(colors.artworkHeight), 1)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        guard let texture = device?.makeTexture(descriptor: descriptor) else { return nil }
        // A clear pixel leaves the colours alone when there is no cover.
        let pixels = colors.artworkWidth > 0 ? colors.artwork as Data : Data(count: 4)
        pixels.withUnsafeBytes { buffer in
            guard let bytes = buffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4
            )
        }
        return texture
    }

    func draw(in layer: CAMetalLayer, isMoving: Bool) {
        guard let device, let pipeline = FluidShader.pipeline(for: device), !target.isEmpty,
              let drawable = layer.nextDrawable(), let commands = queue?.makeCommandBuffer()
        else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        if isMoving, let motion {
            if !isListening {
                isListening = true
                motion.start()
            }
            let elapsed = Float(lastFrame.map { now - $0 } ?? 0)
            values.withUnsafeMutableBytes { motion.advance(deltaSeconds: elapsed, output: $0.baseAddress!) }
            lastFrame = now
        }
        let inputs = material(at: now)
            + [Float(drawable.texture.width), Float(drawable.texture.height), fade(at: now)]
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(values, length: values.count * 4, index: 0)
        encoder.setFragmentBytes(inputs, length: inputs.count * 4, index: 1)
        encoder.setFragmentTexture(oldArtwork, index: 0)
        encoder.setFragmentTexture(artwork, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }
}

/// The dark specks Echo lays over the bands, which also hide steps between their shades.
@MainActor
private enum FilmGrain {
    static let tile: CGImage? = {
        guard let url = Bundle.main.url(
            forResource: "noise-filmgrain", withExtension: "png",
            subdirectory: "compose-resources/composeResources/echo.client.generated.resources/files/shaders"
        ), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let pixels = context.data?.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4) else { return nil }
        for index in 0..<(image.width * image.height) {
            // Echo's contrast boost, around the picture's average.
            let alpha = min(max(247 * 4 + 140 - 4 * Int(pixels[index * 4 + 3]), 0), 255)
            for channel in 0..<3 { pixels[index * 4 + channel] = 0 }
            pixels[index * 4 + 3] = UInt8(alpha)
        }
        return context.makeImage()
    }()
}

extension MTLDevice {
    /// Compiled by the app, as Xcode only can with an extra download.
    func backdropPipeline(source: String, vertex: String, fragment: String) -> (any MTLRenderPipelineState)? {
        do {
            let library = try makeLibrary(source: source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("The player's shader did not compile: \(error)")
            return nil
        }
    }
}

/// Echo's WavyGrainyShader in Metal.
@MainActor
private enum FluidShader {
    private static var cached: (any MTLRenderPipelineState)?

    static func pipeline(for device: any MTLDevice) -> (any MTLRenderPipelineState)? {
        if let cached { return cached }
        cached = device.backdropPipeline(source: source, vertex: "fluidVertex", fragment: "fluidFragment")
        return cached
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Motion {
        packed_float2 tilt, cameraOffset;
        float cameraAngle;
        packed_float2 phaseA, phaseB;
        packed_float3 phaseC;
        float foldGain, energy;
        packed_float3 vortex0, vortex1;
        packed_float2 flow[49];
    };

    struct Material {
        packed_float3 colorA, colorB, colorC, multiplier, offset;
        packed_float2 tones, size;
        float fade;
    };

    vertex float4 fluidVertex(uint id [[vertex_id]]) {
        return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
    }

    static float2x2 rotation(float angle) {
        float c = cos(angle), s = sin(angle);
        return float2x2(float2(c, -s), float2(s, c));
    }

    static float2 displacement(constant Motion &motion, float2 uv) {
        float2 grid = clamp(uv * 4 + 1, 0.0, 5.9999);
        int2 cell = int2(grid);
        float2 blend = fract(grid);
        blend = blend * blend * (3 - 2 * blend);
        int index = cell.y * 7 + cell.x;
        return mix(
            mix(float2(motion.flow[index]), float2(motion.flow[index + 1]), blend.x),
            mix(float2(motion.flow[index + 7]), float2(motion.flow[index + 8]), blend.x), blend.y);
    }

    static float2 swirl(float2 q, float3 vortex, float2 scale) {
        float2 center = (vortex.xy - 0.5) * scale;
        float2 d = q - center;
        return center + rotation(vortex.z * exp(-dot(d, d) * 0.85)) * d;
    }

    static float3 shade(float3 color, float field, float chromaBoost, float2 tones) {
        const float3 weights = float3(0.2126, 0.7152, 0.0722);
        float3 linear = mix(color / 12.92, pow((max(color, 0.0) + 0.055) / 1.055, 2.4), step(0.04045, color));
        float base = dot(linear, weights);
        // Boosts stay inside the gamut, so no channel clips to zero.
        float lowest = min3(linear.r, linear.g, linear.b);
        float safe = base > 0.0001 && lowest < base ? base * 0.92 / (base - lowest) : chromaBoost;
        linear = base + (linear - base) * min(chromaBoost, max(1.0, safe));
        float luminance = dot(linear, weights);
        float target = clamp(mix(luminance, mix(tones.x, tones.y, field), 0.84), tones.x, tones.y);
        // Exposure comes first to keep the hue. White is added once the strongest channel is full.
        float peak = max3(linear.r, linear.g, linear.b);
        float gain = min(target / max(luminance, 0.00001), 1 / max(peak, 0.00001));
        float exposed = luminance * gain;
        float lift = clamp((target - exposed) / max(1 - exposed, 0.00001), 0.0, 1.0);
        float3 shaded = mix(linear * gain, 1.0, lift);
        return mix(shaded * 12.92, 1.055 * pow(max(shaded, 0.0), 0.4166667) - 0.055, step(0.0031308, shaded));
    }

    static float4 sampleCover(texture2d<float> cover, float2 uv) {
        constexpr sampler smooth(filter::linear, address::clamp_to_edge);
        float2 size = float2(cover.get_width(), cover.get_height());
        return cover.sample(smooth, (uv * (size - 1) + 0.5) / size);
    }

    fragment float4 fluidFragment(
        float4 position [[position]],
        constant Motion &motion [[buffer(0)]],
        constant Material &material [[buffer(1)]],
        texture2d<float> oldCover [[texture(0)]],
        texture2d<float> cover [[texture(1)]]
    ) {
        float2 size = material.size;
        float reference = max(max(size.x, size.y), 1.0);
        float2 phaseA = motion.phaseA, phaseB = motion.phaseB;
        float3 phaseC = motion.phaseC;
        float3 colorA = material.colorA, colorB = material.colorB, colorC = material.colorC;
        float energy = motion.energy;

        float2 p = (position.xy - 0.5 * size) / reference;
        p += float2(motion.tilt) * 0.02 + float2(motion.cameraOffset) * 0.01;
        p = rotation(motion.cameraAngle) * p;

        float scale = 2.45;
        float fold = 1 + motion.foldGain * 0.22;
        float2 q = p * scale;
        q -= displacement(motion, position.xy / max(size, 1.0)) * 0.45;
        q.x += 0.36 * fold * sin(q.y * 1.55 + phaseA.x) + 0.20 * cos(q.x * 1.25 - phaseA.y);
        q.y += 0.36 * fold * cos(q.x * 1.45 - phaseB.x) + 0.20 * sin(q.y * 1.35 + phaseB.y);
        q = swirl(q, motion.vortex0, size / reference * scale);
        q = swirl(q, motion.vortex1, size / reference * scale);

        float2 uv = float2(
            smoothstep(-1.05, 1.05, q.x * 0.68 + 0.24 * sin(phaseC.x)),
            smoothstep(-1.05, 1.05, q.y * 0.68 + 0.24 * cos(phaseC.y)));
        float3 color = mix(mix(colorA, colorB, uv.x * 0.65), colorC, uv.y * 0.24);

        float4 art = mix(sampleCover(oldCover, uv), sampleCover(cover, uv), material.fade);
        float3 graded = art.rgb * float3(material.multiplier) + float3(material.offset) * art.a;
        // The hue of near-black pixels is mostly noise, so the main colours stand in for them.
        float reliable = smoothstep(0.025, 0.095, max3(art.r, art.g, art.b));
        color = mix(color, mix(mix(colorA, colorB, uv.x * 0.5), graded, reliable), art.a);

        // Bright crests where rotating waves meet. Beats round and widen them.
        float2 turned = rotation(phaseC.z) * q;
        float w1 = sin(turned.x * 2.25 + turned.y * 1.45 + phaseA.x);
        float w2 = sin(turned.x * -1.65 + turned.y * 2.45 - phaseB.x + 1.4);
        float w3 = sin(q.x * 1.35 - q.y * 1.85 + phaseC.x);
        float crease = w1 + w2 + w3 * 0.55;
        float blur = 0.58 * energy;
        float softened = blur > 0.0001 ? sqrt(crease * crease + blur * blur) - blur : abs(crease);
        float crest = max(0.0001, 1 - softened * mix(0.85, 0.46, energy));
        float caustic = pow(crest, mix(5.2, 1.9, energy)) * mix(1.0, 0.86, energy);
        float depth = smoothstep(-1.4, 1.4, w1 - w2);
        float field = clamp(depth * 0.24 + caustic * (0.86 + 0.08 * energy), 0.0, 1.0);
        return float4(shade(color, field, 1.32 + 0.14 * caustic, material.tones), 1);
    }
    """
}
