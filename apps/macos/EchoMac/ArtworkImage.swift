import ImageIO
import SwiftUI

/// Loads artwork from disk or the network, scaled down to the size it is shown at.
final class ArtworkLoader: Sendable {
    static let shared = ArtworkLoader()

    private let cache = Cache()

    func cached(_ uri: String, maxPixels: Int) -> NSImage? {
        cache.images.object(forKey: "\(maxPixels):\(uri)" as NSString)
    }

    func image(_ uri: String, headers: [String: String], maxPixels: Int) async -> NSImage? {
        if let image = cached(uri, maxPixels: maxPixels) { return image }
        guard let url = URL(string: uri), let image = await Self.load(url, headers, maxPixels) else { return nil }
        let bytes = Int(image.size.width * image.size.height) * 4
        cache.images.setObject(image, forKey: "\(maxPixels):\(uri)" as NSString, cost: bytes)
        return image
    }

    /// Not isolated to an actor, so reading and decoding stay off the main thread.
    private nonisolated static func load(_ url: URL, _ headers: [String: String], _ maxPixels: Int) async -> NSImage? {
        let source: CGImageSource?
        if url.isFileURL {
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        } else {
            var request = URLRequest(url: url)
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
            source = CGImageSourceCreateWithData(data as CFData, nil)
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }

    /// `NSCache` is safe to use from any thread.
    private final class Cache: @unchecked Sendable {
        let images = NSCache<NSString, NSImage>()
        init() {
            images.countLimit = 500
            // Large covers take 4 MB each.
            images.totalCostLimit = 160 << 20
        }
    }
}

/// Artwork that fills whatever frame it is given.
struct ArtworkImage: View {
    let uri: String?
    var headers: [String: String] = [:]
    let symbol: String
    let maxPixels: Int
    @State private var loaded: NSImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image = uri.flatMap({ ArtworkLoader.shared.cached($0, maxPixels: maxPixels) }) ?? loaded {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(.quaternary).overlay {
                        Image(systemName: symbol).imageScale(.large).foregroundStyle(.secondary)
                    }
                }
            }
            .clipped()
            .task(id: uri) {
                loaded = nil
                guard let uri else { return }
                loaded = await ArtworkLoader.shared.image(uri, headers: headers, maxPixels: maxPixels)
            }
            .accessibilityHidden(true)
    }
}
