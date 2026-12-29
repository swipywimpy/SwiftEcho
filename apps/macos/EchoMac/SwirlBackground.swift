import CoreImage
import Metal
import QuartzCore
import SwiftUI

/// The cover, or what a video shows, blurred beyond recognition and slowly swirling, as in Apple Music.
struct SwirlBackground: View {
    let picture: NSImage
    /// How long the picture before takes to fade over.
    var fade = 0.6
    var isMoving = true
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        SwirlSurface(picture: picture, fade: fade, isMoving: isMoving && !reducesMotion)
            .overlay(.black.opacity(0.45))
            .allowsHitTesting(false)
    }
}

/// Swirls what a video shows, looking at it once a second.
struct VideoSwirlBackground: View {
    let video: PlayerModel.Video
    @State private var picture: NSImage?

    var body: some View {
        ZStack {
            if let picture { SwirlBackground(picture: picture, fade: 1).transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.6), value: picture == nil)
        .task(id: video) {
            guard let item = video.player.currentItem else { return }
            let sampler = VideoSampler(item)
            defer { sampler.stop() }
            while !Task.isCancelled {
                let new = sampler.image()
                if let new { picture = new }
                // The first picture takes a moment to arrive.
                try? await Task.sleep(for: .seconds(new == nil ? 0.2 : 1))
            }
        }
    }
}

private struct SwirlSurface: NSViewRepresentable {
    let picture: NSImage
    let fade: Double
    let isMoving: Bool

    func makeCoordinator() -> SwirlRenderer { SwirlRenderer() }

    /// Too slow for more frames to be noticed.
    func makeNSView(context: Context) -> MetalBackdropView {
        MetalBackdropView(renderer: context.coordinator, maximumFrameRate: 30)
    }

    func updateNSView(_ view: MetalBackdropView, context: Context) {
        context.coordinator.show(picture, fade: isMoving ? fade : 0)
        view.isMoving = isMoving
        view.redraw()
    }

    static func dismantleNSView(_ view: MetalBackdropView, coordinator: SwirlRenderer) { view.isMoving = false }
}

@MainActor
private final class SwirlRenderer: BackdropRenderer {
    let device = MTLCreateSystemDefaultDevice()
    private lazy var queue = device?.makeCommandQueue()
    private var picture: NSImage?
    private var old: (any MTLTexture)?
    private var new: (any MTLTexture)?
    /// Waits for the fade before it, so that nothing jumps.
    private var next: (texture: any MTLTexture, fade: Double)?
    private var changed: CFTimeInterval = 0
    private var duration = 0.0

    func rest() {}

    func show(_ picture: NSImage, fade: Double) {
        guard picture !== self.picture else { return }
        self.picture = picture
        guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil), let texture = blurred(image)
        else { return }
        if new == nil || fade == 0 {
            (old, new, next, duration) = (texture, texture, nil, 0)
        } else {
            next = (texture, fade)
        }
    }

    /// Small, since the blur leaves no detail, and with half floats, since its shades are too fine for bytes.
    private func blurred(_ picture: CGImage) -> (any MTLTexture)? {
        let side = 128
        let image = CIImage(cgImage: picture)
        guard let device, image.extent.width > 0, image.extent.height > 0 else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let small = image
            .transformed(by: .init(scaleX: Double(side) / image.extent.width, y: Double(side) / image.extent.height))
            .clampedToExtent()
        // The overall colour runs through everything, which keeps white and black parts from standing out.
        let soft = small.applyingGaussianBlur(sigma: 18).cropped(to: bounds)
            .applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: small.applyingGaussianBlur(sigma: 70).cropped(to: bounds), kCIInputTimeKey: 0.45,
            ])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.6])
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: side, height: side, mipmapped: false
        )
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var pixels = Data(count: side * side * 8)
        pixels.withUnsafeMutableBytes { buffer in
            guard let bytes = buffer.baseAddress else { return }
            Self.context.render(
                soft, toBitmap: bytes, rowBytes: side * 8, bounds: bounds, format: .RGBAh,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
            )
            texture.replace(
                region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: bytes, bytesPerRow: side * 8
            )
        }
        return texture
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    func draw(in layer: CAMetalLayer, isMoving: Bool) {
        let now = CACurrentMediaTime()
        if let next, now - changed >= duration {
            (old, new, duration, changed) = (new, next.texture, next.fade, now)
            self.next = nil
        }
        guard let device, new != nil, let pipeline = SwirlShader.pipeline(for: device),
              let drawable = layer.nextDrawable(), let commands = queue?.makeCommandBuffer()
        else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        // Every speed in the shader is a multiple of 0.01, so it is back where it started after this long.
        let time = isMoving ? now.truncatingRemainder(dividingBy: 200 * .pi) : 12
        let fade = duration > 0 ? min((now - changed) / duration, 1) : 1
        let inputs = [Float(drawable.texture.width), Float(drawable.texture.height), Float(time), Float(fade)]
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(inputs, length: inputs.count * 4, index: 0)
        encoder.setFragmentTexture(old, index: 0)
        encoder.setFragmentTexture(new, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }
}

@MainActor
private enum SwirlShader {
    private static var cached: (any MTLRenderPipelineState)?

    static func pipeline(for device: any MTLDevice) -> (any MTLRenderPipelineState)? {
        if let cached { return cached }
        cached = device.backdropPipeline(source: source, vertex: "swirlVertex", fragment: "swirlFragment")
        return cached
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Inputs {
        packed_float2 size;
        float time, fade;
    };

    vertex float4 swirlVertex(uint id [[vertex_id]]) {
        return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
    }

    static float2 turn(float2 p, float angle) {
        float c = cos(angle), s = sin(angle);
        return float2(c * p.x - s * p.y, s * p.x + c * p.y);
    }

    /// Turns what is near the center further than what is far from it.
    static float2 twist(float2 p, float2 center, float angle, float tightness) {
        float2 d = p - center;
        return center + turn(d, angle * exp(-dot(d, d) * tightness));
    }

    fragment float4 swirlFragment(
        float4 position [[position]],
        constant Inputs &in [[buffer(0)]],
        texture2d<float> oldCover [[texture(0)]],
        texture2d<float> cover [[texture(1)]]
    ) {
        constexpr sampler smooth(filter::linear, address::mirrored_repeat);
        float2 size = in.size;
        float t = in.time;
        // The longer side goes from -1 to 1.
        float2 p = (position.xy - 0.5 * size) / max(max(size.x, size.y), 1.0) * 2;

        p = twist(p, float2(0.55 * cos(t * 0.11), 0.35 * sin(t * 0.13)), 1.7 + 0.6 * sin(t * 0.17), 1.1);
        p = twist(p, float2(0.60 * sin(t * 0.07 + 2), 0.40 * cos(t * 0.09 + 1)), -1.4 + 0.5 * cos(t * 0.15), 1.4);

        // The whole cover, with two turning copies floating over it.
        float2 places[3] = {
            turn(p, t * 0.08) * 0.42,
            turn(p - float2(0.55 * cos(t * 0.10), 0.35 * sin(t * 0.10)), -t * 0.14) * 0.60,
            turn(p - float2(0.60 * cos(t * 0.06 + 3), 0.40 * sin(t * 0.12 + 3)), t * 0.18) * 0.55,
        };
        float shares[3] = {
            1,
            0.75 * smoothstep(1.0, 0.1, length(places[1]) * 1.7),
            0.65 * smoothstep(1.0, 0.1, length(places[2]) * 1.7),
        };
        float3 color = 0;
        for (int i = 0; i < 3; i++) {
            float2 uv = places[i] + 0.5;
            color = mix(color, mix(oldCover.sample(smooth, uv).rgb, cover.sample(smooth, uv).rgb, in.fade), shares[i]);
        }

        // Hides the steps between shades.
        float noise = fract(sin(dot(position.xy, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
        return float4(color + noise / 200, 1);
    }
    """
}
