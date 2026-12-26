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

    private let memory: NSCache<NSString, DecodedImage> = {
        let cache = NSCache<NSString, DecodedImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    private var inFlight: [String: Task<DecodedImage?, Never>] = [:]

    private init() {}

    /// The decoded image if it's already in memory: for drawing a view's
    /// first frame without waiting.
    func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        cachedPicture(url, maxPixel: maxPixel)?.image
    }

    func image(_ url: URL, maxPixel: Int) async -> UIImage? {
        await picture(url, maxPixel: maxPixel)?.image
    }

    func cachedPicture(_ url: URL, maxPixel: Int) -> DecodedImage? {
        memory.object(forKey: Self.key(url, maxPixel) as NSString)
    }

    /// The picture, with other versions of a small logo that would
    /// disappear on a dark page or on its own colour.
    func picture(_ url: URL, maxPixel: Int) async -> DecodedImage? {
        let key = Self.key(url, maxPixel)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let running = inFlight[key] { return await running.value }

        let task = Task<DecodedImage?, Never> {
            guard let (data, response) = try? await NetworkCache.session.data(from: url),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
            else { return nil }
            return await Task.detached(priority: .userInitiated) {
                ImagePipeline.decode(data, maxPixel: maxPixel).map {
                    DecodedImage($0, checksContrast: maxPixel <= ImagePipeline.logoPixels)
                }
            }.value
        }
        inFlight[key] = task
        let picture = await task.value
        inFlight[key] = nil
        if let picture { memory.setObject(picture, forKey: key as NSString, cost: picture.cost) }
        return picture
    }

    /// The largest decode a team logo or league icon needs. Bigger pictures
    /// are artwork, and skip the contrast check.
    nonisolated static let logoPixels = 192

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

/// A finished, immutable picture from the decoding thread.
final class DecodedImage: @unchecked Sendable {
    let image: UIImage
    /// A black logo redrawn in white, or a dark one lightened, for a dark page.
    let forDark: UIImage?
    /// A logo of one colour, and its pale version for a card in that colour.
    private let colour: [Double]?
    private let pale: UIImage?

    init(_ image: UIImage, checksContrast: Bool) {
        self.image = image
        guard checksContrast, let pixels = LogoPixels(image) else { (forDark, colour, pale) = (nil, nil, nil); return }
        let (rgba, width, height) = (pixels.rgba, pixels.width, pixels.height)
        forDark = if LogoContrast.vanishesOnDark(rgba: rgba, width: width, height: height) {
            pixels.redrawn(LogoContrast.flipped(rgba: rgba))
        } else if LogoContrast.isDimOnDark(rgba: rgba, width: width, height: height) {
            pixels.redrawn(LogoContrast.lifted(rgba: rgba, by: 0.6))
        } else { nil }
        colour = LogoContrast.onlyColour(rgba: rgba, width: width, height: height)
        pale = colour == nil ? nil : pixels.redrawn(LogoContrast.lifted(rgba: rgba, by: 0.85))
    }

    /// The version that shows on the current background: a page, or a team's
    /// colour as a hex.
    func image(on scheme: ColorScheme, ground: String? = nil) -> UIImage {
        if let ground, let colour, let pale, LogoContrast.blends(colour, intoHex: ground) { return pale }
        return scheme == .dark ? forDark ?? image : image
    }

    var cost: Int {
        [image, forDark, pale].compactMap { $0?.cgImage }.reduce(0) { $0 + $1.bytesPerRow * $1.height }
    }
}

/// A small picture's pixels, premultiplied RGBA.
private struct LogoPixels {
    let rgba: [UInt8]
    let width: Int
    let height: Int

    private static let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    private static var space: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB() }

    init?(_ image: UIImage) {
        guard let source = image.cgImage, source.width > 0, source.height > 0 else { return nil }
        let width = source.width, height = source.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: Self.space, bitmapInfo: Self.info) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        (rgba, self.width, self.height) = (bytes, width, height)
    }

    func redrawn(_ bytes: [UInt8]) -> UIImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let result = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                   bytesPerRow: width * 4, space: Self.space, bitmapInfo: CGBitmapInfo(rawValue: Self.info),
                                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: result)
    }
}

/// An image from the network, downsampled to `size` and cached decoded.
///
/// A black logo shown whole (`.fit`) is drawn in white in dark mode, a dark
/// one lighter, and one in the colour of the card it sits on pale.
///
/// Shows `placeholder` until the picture is ready, then fades it in. A
/// picture already in memory is drawn in the first frame, with no fade.
struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    /// The size the image is drawn at, in points. For a picture that fills
    /// a flexible frame, pass the largest it will be.
    let size: CGSize
    var contentMode: ContentMode = .fill
    /// The colour behind a logo, as a hex, when it isn't the page.
    var ground: String?
    @ViewBuilder var placeholder: () -> Placeholder

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var loaded: DecodedImage?
    @State private var loadedURL: URL?

    var body: some View {
        let current = picture
        ZStack {
            if let current {
                Image(uiImage: contentMode == .fit ? current.image(on: colorScheme, ground: ground) : current.image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url, current == nil else { return }
            let picture = await ImagePipeline.shared.picture(url, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            loaded = picture
            loadedURL = url
        }
    }

    private var maxPixel: Int {
        ImagePipeline.bucket(max(size.width, size.height) * displayScale)
    }

    /// What's loaded for this URL, or already decoded in memory.
    private var picture: DecodedImage? {
        guard let url else { return nil }
        if loadedURL == url, let loaded { return loaded }
        return ImagePipeline.shared.cachedPicture(url, maxPixel: maxPixel)
    }
}

extension RemoteImage where Placeholder == Color {
    init(url: URL?, size: CGSize, contentMode: ContentMode = .fill) {
        self.init(url: url, size: size, contentMode: contentMode) { Color.clear }
    }
}
#endif
