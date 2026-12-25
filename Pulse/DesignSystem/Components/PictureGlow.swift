import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - The picture's palette

/// The colours a market's picture is made of, and where they sit in it.
///
/// Found once per picture from a 40-pixel copy: k-means in OKLab, where
/// distances match what people see, then weighted so colour that catches
/// the eye counts more than a large grey. Each colour keeps its place in
/// the picture, so the glow puts the flag's red where the flag is red.
struct PicturePalette: Sendable, Equatable {
    struct Swatch: Sendable, Equatable {
        /// Where the colour sits in the picture, 0...1 from the top left.
        var x: Double
        var y: Double
        /// How much of the picture it fills, 0...1.
        var weight: Double
        /// The colour toned for each page: deep enough under white text,
        /// pale enough under black.
        var dark: RGB
        var light: RGB
    }

    struct RGB: Sendable, Equatable {
        var r: Double, g: Double, b: Double
        var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    }

    var swatches: [Swatch]

    /// The palette of `image`, or nil for an image with nothing to see.
    nonisolated static func make(from image: CGImage) -> PicturePalette? {
        let side = 40
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        var points: [(lab: SIMD3<Double>, x: Double, y: Double)] = []
        points.reserveCapacity(side * side)
        for row in 0..<side {
            for column in 0..<side {
                let i = (row * side + column) * 4
                let alpha = Double(pixels[i + 3])
                guard alpha > 128 else { continue }
                let rgb = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / alpha
                points.append((OKLab.from(rgb), Double(column) / Double(side - 1), Double(row) / Double(side - 1)))
            }
        }
        guard points.count >= 32 else { return nil }

        // k-means, seeded evenly through the picture so the same picture
        // always gives the same palette.
        let k = 9
        var centres = (0..<k).map { points[$0 * points.count / k].lab }
        var assignment = [Int](repeating: 0, count: points.count)
        for _ in 0..<20 {
            for (i, point) in points.enumerated() {
                var best = 0, bestDistance = Double.infinity
                for (j, centre) in centres.enumerated() {
                    let d = point.lab - centre
                    let distance = (d * d).sum()
                    if distance < bestDistance { bestDistance = distance; best = j }
                }
                assignment[i] = best
            }
            var sums = [SIMD3<Double>](repeating: .zero, count: k), counts = [Int](repeating: 0, count: k)
            for (i, point) in points.enumerated() { sums[assignment[i]] += point.lab; counts[assignment[i]] += 1 }
            for j in 0..<k where counts[j] > 0 { centres[j] = sums[j] / Double(counts[j]) }
        }

        struct Cluster { var lab: SIMD3<Double>; var weight: Double; var x: Double; var y: Double
            var chroma: Double { (lab.y * lab.y + lab.z * lab.z).squareRoot() }
            var hue: Double { atan2(lab.z, lab.y) }
            var score: Double {
                let dim = lab.x > 0.93 || lab.x < 0.12 ? 0.4 : 1
                return weight * (0.25 + chroma * 6) * dim
            }
        }
        var clusters: [Cluster] = (0..<k).compactMap { j in
            let members = points.indices.filter { assignment[$0] == j }
            guard !members.isEmpty else { return nil }
            let n = Double(members.count)
            return Cluster(lab: centres[j], weight: n / Double(points.count),
                           x: members.map { points[$0].x }.reduce(0, +) / n,
                           y: members.map { points[$0].y }.reduce(0, +) / n)
        }
        clusters.sort { $0.score > $1.score }

        // Up to three, each a colour of its own: two reds count once.
        var picked: [Cluster] = []
        for cluster in clusters where cluster.weight >= 0.03 {
            let distinct = picked.allSatisfy { other in
                let d = cluster.lab - other.lab
                let distance = (d * d).sum().squareRoot()
                var hueGap = abs(cluster.hue - other.hue).truncatingRemainder(dividingBy: 2 * .pi)
                if hueGap > .pi { hueGap = 2 * .pi - hueGap }
                return distance > 0.08 && (hueGap > 0.45 || min(cluster.chroma, other.chroma) < 0.03 || distance > 0.16)
            }
            if distinct { picked.append(cluster) }
            if picked.count == 3 { break }
        }
        guard !picked.isEmpty else { return nil }
        let colourless = picked.map(\.chroma).max() ?? 0 < 0.035

        func tone(_ c: Cluster, dark: Bool) -> RGB {
            var chroma = c.chroma, hue = c.hue
            if colourless {
                // A picture with no colour: a quiet lilac, the brand's own.
                chroma = 0.045; hue = atan2(-0.13, 0.03)
            } else if chroma < 0.03 {
                // A grey in a colourful picture stays grey.
                return OKLab.rgb(lightness: dark ? 0.3 : 0.955, chroma: dark ? 0.008 : 0.006, hue: hue)
            }
            if dark {
                return OKLab.rgb(lightness: min(max(0.42 + c.lab.x * 0.14, 0.4), 0.54),
                                 chroma: min(max(chroma * 1.1, 0.05), 0.16), hue: hue)
            }
            return OKLab.rgb(lightness: min(max(0.9 + c.lab.x * 0.04, 0.9), 0.94),
                             chroma: min(max(chroma * 0.55, 0.03), 0.075), hue: hue)
        }
        return PicturePalette(swatches: picked.map {
            Swatch(x: $0.x, y: $0.y, weight: $0.weight, dark: tone($0, dark: true), light: tone($0, dark: false))
        })
    }
}

/// OKLab, the colour space where equal steps look equal.
private enum OKLab {
    nonisolated static func from(_ srgb: SIMD3<Double>) -> SIMD3<Double> {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = linear(srgb.x), g = linear(srgb.y), b = linear(srgb.z)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    nonisolated static func rgb(lightness L: Double, chroma C: Double, hue h: Double) -> PicturePalette.RGB {
        let a = C * cos(h), b = C * sin(h)
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        func gamma(_ c: Double) -> Double {
            let c = min(max(c, 0), 1)
            return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        return .init(r: gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                     g: gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                     b: gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}

// MARK: - Cache

/// Palettes, glows and full-screen pictures, made once and kept.
///
/// Everything is made off the main thread and drawn as a finished image,
/// so nothing is blurred or computed while a page scrolls.
@MainActor
final class GlowCache {
    static let shared = GlowCache()
    private let glows: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 60
        return cache
    }()
    private let backdrops: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 8
        // A full-screen picture takes up to 10 MB. iOS closes an app that
        // holds too much, so these get a ceiling of their own.
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    private var palettes: [URL: PicturePalette] = [:]
    private init() {}

    private func key(_ url: URL, dark: Bool) -> NSString { "\(dark ? "d" : "l")|\(url.absoluteString)" as NSString }

    func cachedGlow(_ url: URL, dark: Bool) -> UIImage? { glows.object(forKey: key(url, dark: dark)) }

    func palette(for url: URL) async -> PicturePalette? {
        if let hit = palettes[url] { return hit }
        guard let small = await ImagePipeline.shared.image(url, maxPixel: 64), let cgImage = small.cgImage else { return nil }
        let box = ImageBox(image: cgImage)
        let palette = await Task.detached(priority: .utility) { PicturePalette.make(from: box.image) }.value
        if let palette { palettes[url] = palette }
        return palette
    }

    /// The glow for a page: the palette's colours laid out where they sit
    /// in the picture, drawn small; stretched across the screen it is
    /// already perfectly smooth.
    func glow(for url: URL, dark: Bool) async -> UIImage? {
        if let hit = cachedGlow(url, dark: dark) { return hit }
        guard let found = await self.palette(for: url) else { return nil }
        let rendered = await Task.detached(priority: .utility) {
            GlowCache.render(found, dark: dark).map(ImageBox.init)
        }.value
        guard let rendered else { return nil }
        let image = UIImage(cgImage: rendered.image)
        glows.setObject(image, forKey: key(url, dark: dark))
        return image
    }

    /// Where the page's first line sits in the glow, as a fraction of its
    /// height: the glow reaches up past the top of the screen.
    nonisolated static let screenTop = (PictureGlow.reach - 100) / (PictureGlow.defaultHeight + PictureGlow.reach)
    /// How much of the glow the coloured part covers.
    nonisolated static let colourSpan = 440 / (PictureGlow.defaultHeight + PictureGlow.reach)

    nonisolated private static func render(_ palette: PicturePalette, dark: Bool) -> CGImage? {
        let width = 96, height = (96 * (PictureGlow.defaultHeight + PictureGlow.reach) / 390).whole
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let w = Double(width), h = Double(height)
        // Core Graphics counts from the bottom; draw as if from the top.
        context.translateBy(x: 0, y: h)
        context.scaleBy(x: 1, y: -1)

        let canvas = dark ? CGColor(srgbRed: 11 / 255, green: 11 / 255, blue: 13 / 255, alpha: 1)
                          : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        context.setFillColor(canvas)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        guard let first = palette.swatches.first else { return context.makeImage() }
        let base = dark ? first.dark : first.light
        context.setFillColor(CGColor(srgbRed: base.r, green: base.g, blue: base.b, alpha: dark ? 0.4 : 0.5))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for (index, swatch) in palette.swatches.enumerated().reversed() {
            let c = dark ? swatch.dark : swatch.light
            let middle = index == 0 ? 0.95 : 0.85
            let colours = [1.0, middle, 0].map { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: $0) } as CFArray
            guard let gradient = CGGradient(colorsSpace: space, colors: colours, locations: [0, 0.28, 1]) else { continue }
            let centre = CGPoint(x: (0.08 + swatch.x * 0.84) * w,
                                 y: (screenTop + (0.10 + swatch.y * 0.46) * colourSpan) * h)
            let rx = (0.44 + swatch.weight * 0.64) * w
            let ry = (0.30 + swatch.weight * 0.44) * colourSpan * h
            context.saveGState()
            context.translateBy(x: centre.x, y: centre.y)
            context.scaleBy(x: rx, y: ry)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            context.restoreGState()
        }
        return context.makeImage()
    }

    // MARK: Full-screen pictures

    func cachedBackdrop(_ url: URL) -> UIImage? { backdrops.object(forKey: url.absoluteString as NSString) }

    /// The picture itself, at the screen's full resolution.
    ///
    /// Many market pictures are about 600 pixels wide; an iPhone screen is
    /// nearly 1200. A small picture is scaled up once with Lanczos and a
    /// light sharpen, which keeps edges crisp where plain stretching would
    /// smear them. A big picture is only decoded to the size it covers.
    func backdrop(for url: URL) async -> UIImage? {
        if let hit = cachedBackdrop(url) { return hit }
        let target = 1600
        guard let decoded = await ImagePipeline.shared.image(url, maxPixel: target), let cgImage = decoded.cgImage else { return nil }
        let box = ImageBox(image: cgImage)
        let finished = await Task.detached(priority: .userInitiated) {
            GlowCache.upscale(box.image, to: target).map(ImageBox.init) ?? box
        }.value
        let image = UIImage(cgImage: finished.image)
        backdrops.setObject(image, forKey: url.absoluteString as NSString,
                            cost: finished.image.bytesPerRow * finished.image.height)
        return image
    }

    nonisolated private static func upscale(_ image: CGImage, to target: Int) -> CGImage? {
        let longSide = max(image.width, image.height)
        // Only small pictures need help; a little upscaling looks fine as is.
        guard longSide < 1100 else { return nil }
        let scale = Double(target) / Double(longSide)
        let input = CIImage(cgImage: image)
        let lanczos = CIFilter.lanczosScaleTransform()
        lanczos.inputImage = input
        lanczos.scale = Float(scale)
        lanczos.aspectRatio = 1
        let sharpen = CIFilter.sharpenLuminance()
        sharpen.inputImage = lanczos.outputImage
        sharpen.sharpness = 0.45
        sharpen.radius = 1.6
        guard let output = sharpen.outputImage else { return nil }
        let extent = CGRect(x: 0, y: 0, width: (Double(image.width) * scale).rounded(), height: (Double(image.height) * scale).rounded())
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output.cropped(to: extent), from: extent)
    }

    /// Starts making a picture before it is needed: the welcome's next story.
    func prefetchBackdrop(_ url: URL?) {
        guard let url, cachedBackdrop(url) == nil else { return }
        Task { _ = await backdrop(for: url) }
    }
}

/// Carries a finished image across threads; images are never mutated.
private struct ImageBox: @unchecked Sendable {
    let image: CGImage
}

// MARK: - Market page glow

/// The picture's colours behind the top of a market page.
///
/// Put it in a scroll view's content background, aligned to the top, so it
/// scrolls with the page and nothing redraws as you scroll. It reaches up
/// under the navigation bar and past the top, so a pull-down shows colour,
/// not a hard edge, and fades into the canvas before the chart, so numbers
/// below always sit on plain canvas. Dark pages get deep tones under white
/// text, light pages pale ones under black.
struct PictureGlow: View {
    let url: URL?
    var height: CGFloat = PictureGlow.defaultHeight
    nonisolated static let defaultHeight: CGFloat = 460
    /// How far above the content it reaches.
    nonisolated static let reach: CGFloat = 360

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    init(url: URL?, height: CGFloat = PictureGlow.defaultHeight) {
        self.url = url
        self.height = height
    }

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        ZStack {
            if let image, !reduceTransparency {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(maxWidth: .infinity)
                    .frame(height: height + Self.reach)
                    .overlay { fade }
                    .transition(.opacity.animation(.easeOut(duration: 0.45)))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height + Self.reach, alignment: .top)
        .offset(y: -Self.reach)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: "\(url?.absoluteString ?? "")|\(dark)") {
            guard let url else { image = nil; return }
            if let hit = GlowCache.shared.cachedGlow(url, dark: dark) { image = hit; return }
            let glow = await GlowCache.shared.glow(for: url, dark: dark)
            guard !Task.isCancelled else { return }
            image = glow
        }
    }

    /// Clears the status bar, keeps the colour where the title sits, and
    /// is solid canvas by the chart.
    private var fade: some View {
        let top = GlowCache.screenTop, span = GlowCache.colourSpan
        let stops: [(Double, Double)] = dark
            ? [(0, 0.16), (0.22, 0), (0.48, 0.18), (0.78, 0.78), (1, 1)]
            : [(0, 0), (0.22, 0), (0.48, 0.1), (0.78, 0.78), (1, 1)]
        return LinearGradient(stops: [.init(color: Brand.canvas.opacity(stops[0].1), location: 0)]
            + stops.map { .init(color: Brand.canvas.opacity($0.1), location: top + $0.0 * span) }
            + [.init(color: Brand.canvas, location: 1)],
            startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Welcome picture

/// The story's market picture, sharp and full width across the top of the
/// welcome, drifting slowly closer while the story plays, then fading into
/// the dark where the words sit.
struct PictureBackdrop: View {
    let url: URL?
    /// Seconds the picture drifts for: the story's length.
    var drift: Double = 5

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var shownURL: URL?

    private static let ink = Color(hex: "0B0B0D")

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Self.ink
                if let image, !reduceTransparency {
                    DriftingPicture(image: image, size: CGSize(width: geometry.size.width, height: geometry.size.height * 0.64),
                                    drift: reduceMotion ? 0 : drift)
                        .id(shownURL)
                        .transition(.opacity)
                }
                LinearGradient(stops: [
                    // Dark behind the logo and Skip, clearest just under
                    // them, dark again behind the story's words, and fully
                    // ink before the picture ends, so a pale picture never
                    // shows its bottom edge.
                    .init(color: Self.ink.opacity(0.56), location: 0),
                    .init(color: Self.ink.opacity(0.4), location: 0.09),
                    .init(color: Self.ink.opacity(0.14), location: 0.17),
                    .init(color: Self.ink.opacity(0.5), location: 0.28),
                    .init(color: Self.ink.opacity(0.78), location: 0.4),
                    .init(color: Self.ink.opacity(0.94), location: 0.52),
                    .init(color: Self.ink, location: 0.61)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(.easeInOut(duration: 0.7), value: shownURL)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { image = nil; shownURL = nil; return }
            var picture = GlowCache.shared.cachedBackdrop(url)
            if picture == nil { picture = await GlowCache.shared.backdrop(for: url) }
            guard !Task.isCancelled, let picture else { return }
            image = picture
            shownURL = url
        }
    }
}

/// One picture, filling its frame, easing slowly closer.
private struct DriftingPicture: View {
    let image: UIImage
    let size: CGSize
    let drift: Double
    @State private var close = false

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: size.width, height: size.height)
            .scaleEffect(close ? 1.07 : 1.0)
            .frame(width: size.width, height: size.height)
            .clipped()
            .onAppear {
                guard drift > 0 else { return }
                withAnimation(.linear(duration: drift + 1)) { close = true }
            }
    }
}
#endif
