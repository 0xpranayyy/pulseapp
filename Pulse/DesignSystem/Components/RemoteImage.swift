import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
import ImageIO

/// Market artwork and team logos, decoded at the size they're shown.
///
/// `AsyncImage` decodes every image at full resolution on the main thread
/// and keeps nothing decoded: a 1200-pixel market banner shown in a
/// 44-point row costs ~5 MB of memory and a decode on every scroll back.
/// This pipeline:
///
/// - **Downsamples while decoding** (ImageIO thumbnails), off the main
///   thread, to the pixels the view actually covers.
/// - **Keeps decoded images in memory** (`NSCache`, bounded by bytes, and
///   emptied by the system under pressure), so a row scrolled back into view
///   shows its picture in the same frame, with no fade and no flash.
/// - **Shares one download** between every view asking for the same image
///   at once — a market's art on Home and in Trending at the same time.
/// - **Keeps the bytes on disk** through `NetworkCache`, so a cold launch
///   redraws the feed without refetching.
@MainActor
final class ImagePipeline {
    static let shared = ImagePipeline()

    private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    private init() {}

    /// The decoded image if it's already in memory: for drawing a view's
    /// first frame without waiting.
    func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        memory.object(forKey: Self.key(url, maxPixel) as NSString)
    }

    func image(_ url: URL, maxPixel: Int) async -> UIImage? {
        let key = Self.key(url, maxPixel)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let running = inFlight[key] { return await running.value }

        let task = Task<UIImage?, Never> {
            guard let (data, response) = try? await NetworkCache.session.data(from: url),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
            else { return nil }
            return await Task.detached(priority: .userInitiated) {
                ImagePipeline.decode(data, maxPixel: maxPixel).map(SendableImage.init)
            }.value?.image
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image, let cgImage = image.cgImage {
            memory.setObject(image, forKey: key as NSString, cost: cgImage.bytesPerRow * cgImage.height)
        }
        return image
    }

    /// Sizes round up to steps of 64 pixels, so near sizes share one decode.
    static func bucket(_ pixels: CGFloat) -> Int {
        max(64, Int((pixels / 64).rounded(.up)) * 64)
    }

    private static func key(_ url: URL, _ maxPixel: Int) -> String {
        "\(maxPixel)|\(url.absoluteString)"
    }

    /// Decodes straight to a thumbnail no larger than `maxPixel` on its long
    /// side, applying EXIF orientation, and forces the decode now — on this
    /// background thread — rather than at first draw on the main thread.
    nonisolated private static func decode(_ data: Data, maxPixel: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: thumbnail)
    }
}

/// Carries a finished, immutable image from the decoding thread.
private struct SendableImage: @unchecked Sendable {
    let image: UIImage
}

/// An image from the network, downsampled to `size` and cached decoded.
///
/// Shows `placeholder` until the picture is ready, then fades it in. A
/// picture already in memory is drawn in the first frame, with no fade.
struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    /// The size the image is drawn at, in points. For a picture that fills
    /// a flexible frame, pass the largest it will be.
    let size: CGSize
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder

    @Environment(\.displayScale) private var displayScale
    @State private var loaded: UIImage?
    @State private var loadedURL: URL?

    var body: some View {
        let current = image
        ZStack {
            if let current {
                Image(uiImage: current)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url, current == nil else { return }
            let image = await ImagePipeline.shared.image(url, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            loaded = image
            loadedURL = url
        }
    }

    private var maxPixel: Int {
        ImagePipeline.bucket(max(size.width, size.height) * displayScale)
    }

    /// What's loaded for this URL, or already decoded in memory.
    private var image: UIImage? {
        guard let url else { return nil }
        if loadedURL == url, let loaded { return loaded }
        return ImagePipeline.shared.cached(url, maxPixel: maxPixel)
    }
}

extension RemoteImage where Placeholder == Color {
    init(url: URL?, size: CGSize, contentMode: ContentMode = .fill) {
        self.init(url: url, size: size, contentMode: contentMode) { Color.clear }
    }
}
#endif
