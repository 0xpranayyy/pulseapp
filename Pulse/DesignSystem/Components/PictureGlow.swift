import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// A market's picture as a soft wash of its colours.
///
/// Made once per picture from a 96-pixel copy, blurred and saturated off
/// the main thread, then drawn scaled up: a tiny image stretched across the
/// screen is already smooth, so nothing is blurred live and scrolling over
/// it costs nothing.
@MainActor
final class GlowCache {
    static let shared = GlowCache()
    private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 40
        return cache
    }()
    private init() {}

    func cached(_ url: URL) -> UIImage? { memory.object(forKey: url.absoluteString as NSString) }

    func glow(for url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        guard let small = await ImagePipeline.shared.image(url, maxPixel: 96),
              let cgImage = small.cgImage else { return nil }
        let box = GlowBox(image: cgImage)
        let softened = await Task.detached(priority: .utility) {
            GlowCache.soften(box.image).map(GlowBox.init)
        }.value
        guard let softened else { return nil }
        let image = UIImage(cgImage: softened.image)
        memory.setObject(image, forKey: url.absoluteString as NSString)
        return image
    }

    nonisolated private static func soften(_ cgImage: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cgImage)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = input.clampedToExtent()
        blur.radius = 7
        let colours = CIFilter.colorControls()
        colours.inputImage = blur.outputImage
        colours.saturation = 1.6
        colours.brightness = -0.05
        guard let output = colours.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext().createCGImage(output, from: input.extent)
    }
}

/// Carries a finished image across threads; images are never mutated.
private struct GlowBox: @unchecked Sendable {
    let image: CGImage
}

/// The picture's glow behind the top of a page.
///
/// Put it in a scroll view's content background, aligned to the top, so it
/// scrolls with the page and nothing redraws as you scroll. It reaches up
/// under the navigation bar and past the top, so a pull-down shows glow,
/// not a hard edge, and fades into the canvas by `height`, before the
/// chart, so numbers below always sit on plain canvas.
struct PictureGlow: View {
    let url: URL?
    var height: CGFloat = 460
    /// How far above the content it reaches.
    static let reach: CGFloat = 360

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    init(url: URL?, height: CGFloat = 460) {
        self.url = url
        self.height = height
        _image = State(initialValue: url.flatMap { GlowCache.shared.cached($0) })
    }

    var body: some View {
        ZStack {
            if let image, !reduceTransparency {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    // Small pictures blur to grey-brown; a little more
                    // colour keeps the glow clean, the page's own tint.
                    .saturation(1.35)
                    .frame(maxWidth: .infinity)
                    .frame(height: height + Self.reach)
                    .clipped()
                    .overlay { fade }
                    .transition(.opacity.animation(.easeOut(duration: 0.4)))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height + Self.reach, alignment: .top)
        .offset(y: -Self.reach)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url, image == nil else { return }
            let glow = await GlowCache.shared.glow(for: url)
            guard !Task.isCancelled else { return }
            image = glow
        }
    }

    /// Light mode washes the colour paler, so dark text on it stays easy
    /// to read; dark mode lets it show.
    private var fade: some View {
        let wash = colorScheme == .dark ? 0.34 : 0.55
        let top = Self.reach / (height + Self.reach)
        return LinearGradient(stops: [
            .init(color: Brand.canvas.opacity(wash), location: 0),
            .init(color: Brand.canvas.opacity(wash + 0.1), location: top + 0.3 * (1 - top)),
            .init(color: Brand.canvas.opacity(0.85), location: top + 0.72 * (1 - top)),
            .init(color: Brand.canvas, location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }
}

/// A full screen of a picture's colours, dimmed for white text on top:
/// the welcome's stories.
struct PictureBackdrop: View {
    let url: URL?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(hex: "0B0B0D")
            if let image, !reduceTransparency {
                // Filled inside a clear view the size of the screen: a
                // filling image would otherwise report its own, larger
                // size and widen everything laid out beside it.
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                    }
                    .clipped()
                    .id(url)
                    .transition(.opacity)
            }
            LinearGradient(stops: [
                .init(color: Color(hex: "0B0B0D").opacity(0.25), location: 0),
                .init(color: Color(hex: "0B0B0D").opacity(0.6), location: 0.42),
                .init(color: Color(hex: "0B0B0D").opacity(0.9), location: 0.74),
                .init(color: Color(hex: "0B0B0D"), location: 0.92)
            ], startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.6), value: image)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = GlowCache.shared.cached(url) { image = hit; return }
            let glow = await GlowCache.shared.glow(for: url)
            guard !Task.isCancelled else { return }
            image = glow
        }
    }
}
#endif
