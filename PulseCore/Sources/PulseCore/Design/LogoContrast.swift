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

    /// Whether the logo is too dark to make out on a dark page, though not
    /// black: the Champions League's navy, say. Nearly all of it has to be;
    /// a crest with one light part shows by that.
    public static func isDimOnDark(rgba: [UInt8], width: Int, height: Int) -> Bool {
        let count = width * height
        guard count > 0, rgba.count >= count * 4 else { return false }
        let page = luminance(22, 22, 26)
        var pixels = 0, dim = 0
        for i in stride(from: 0, to: count * 4, by: 4) where rgba[i + 3] >= 128 {
            pixels += 1
            let alpha = Double(rgba[i + 3]) / 255
            let light = luminance(Double(rgba[i]) / alpha, Double(rgba[i + 1]) / alpha, Double(rgba[i + 2]) / alpha)
            if (light + 0.05) / (page + 0.05) < 2.2 { dim += 1 }
        }
        guard pixels * 50 > count, pixels * 20 < count * 19 else { return false }
        return Double(dim) >= 0.95 * Double(pixels)
    }

    /// The logo's colour, if it has only one (Liverpool's red bird).
    public static func onlyColour(rgba: [UInt8], width: Int, height: Int) -> [Double]? {
        let count = width * height
        guard count > 0, rgba.count >= count * 4 else { return nil }
        var sum = [0.0, 0, 0], pixels = 0.0
        for i in stride(from: 0, to: count * 4, by: 4) where rgba[i + 3] >= 200 {
            for c in 0..<3 { sum[c] += Double(rgba[i + c]) }
            pixels += 1
        }
        guard pixels * 50 > Double(count), pixels * 20 < Double(count) * 19 else { return nil }
        let mean = sum.map { $0 / pixels }
        var near = 0.0
        for i in stride(from: 0, to: count * 4, by: 4) where rgba[i + 3] >= 200 {
            let away = (0..<3).reduce(0.0) { $0 + pow(Double(rgba[i + $1]) - mean[$1], 2) }
            if away < 60 * 60 { near += 1 }
        }
        return near >= 0.8 * pixels ? mean : nil
    }

    /// Whether a logo of one colour is lost on a team's own colour.
    public static func blends(_ colour: [Double], intoHex hex: String) -> Bool {
        guard colour.count == 3, let value = UInt32(hex.drop { $0 == "#" }, radix: 16) else { return false }
        let ground = [Double(value >> 16 & 255), Double(value >> 8 & 255), Double(value & 255)]
        let away = (0..<3).reduce(0.0) { $0 + pow(colour[$1] - ground[$1], 2) }
        let a = luminance(colour[0], colour[1], colour[2]), b = luminance(ground[0], ground[1], ground[2])
        return away < 120 * 120 && (max(a, b) + 0.05) / (min(a, b) + 0.05) < 1.7
    }

    /// The same logo taken `amount` of the way to white, keeping its hue and
    /// the difference between its shades.
    public static func lifted(rgba: [UInt8], by amount: Double) -> [UInt8] {
        var out = rgba
        for i in stride(from: 0, to: rgba.count - 3, by: 4) where rgba[i + 3] > 0 {
            let alpha = Double(rgba[i + 3])
            for c in 0..<3 {
                let value = Double(rgba[i + c])
                out[i + c] = UInt8(min(max((value + (alpha - value) * amount).rounded(), 0), alpha))
            }
        }
        return out
    }

    private static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func linear(_ value: Double) -> Double {
            let v = min(value / 255, 1)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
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
