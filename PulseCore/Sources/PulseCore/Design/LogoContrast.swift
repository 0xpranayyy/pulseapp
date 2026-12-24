import Foundation

/// About one in five of Polymarket's team logos is solid black, drawn for a
/// light page, and disappears on Pulse's dark one. This finds those and
/// redraws their black parts in white, leaving any colour alone.
///
/// Works on premultiplied RGBA bytes, four per pixel, row by row.
public enum LogoContrast {
    /// Whether the logo is lost on a dark page: black nearly all over, and
    /// black at its outline. False for pictures that fill their frame
    /// (photos, square badges) and for black crests that already show by
    /// their colours or a light border.
    public static func vanishesOnDark(rgba: [UInt8], width: Int, height: Int) -> Bool {
        let count = width * height
        guard count > 0, rgba.count >= count * 4 else { return false }
        func solid(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < width && y < height && rgba[(y * width + x) * 4 + 3] >= 128
        }
        var pixels = 0, dark = 0, edge = 0, darkEdge = 0
        for y in 0..<height {
            for x in 0..<width where solid(x, y) {
                let i = (y * width + x) * 4
                let brightest = max(rgba[i], rgba[i + 1], rgba[i + 2])
                let isDark = Double(brightest) < 0.28 * Double(rgba[i + 3])
                pixels += 1
                if isDark { dark += 1 }
                if !solid(x - 1, y) || !solid(x + 1, y) || !solid(x, y - 1) || !solid(x, y + 1) {
                    edge += 1
                    if isDark { darkEdge += 1 }
                }
            }
        }
        // Too little to be a logo, or a picture with its own background.
        guard pixels * 50 > count, pixels * 20 < count * 19, edge > 0 else { return false }
        // Measured on 450 real logos: the lost ones are at least 76% black,
        // crests that still show at most 66%.
        return Double(dark) >= 0.72 * Double(pixels) && Double(darkEdge) >= 0.6 * Double(edge)
    }

    /// The same logo with black and white swapped. Greys invert, colours
    /// stay, and weak tints blend between the two, so edges keep smooth.
    public static func flipped(rgba: [UInt8]) -> [UInt8] {
        var out = rgba
        for i in stride(from: 0, to: rgba.count - 3, by: 4) where rgba[i + 3] > 0 {
            let alpha = Double(rgba[i + 3])
            let r = Double(rgba[i]), g = Double(rgba[i + 1]), b = Double(rgba[i + 2])
            let chroma = (max(r, g, b) - min(r, g, b)) / alpha
            let t = min(max((chroma - 0.22) / 0.2, 0), 1)
            let keep = t * t * (3 - 2 * t)
            let inverse = alpha - (r + g + b) / 3
            for (offset, value) in [r, g, b].enumerated() {
                let mixed = inverse * (1 - keep) + value * keep
                out[i + offset] = UInt8(min(max(mixed.rounded(), 0), alpha))
            }
        }
        return out
    }
}
