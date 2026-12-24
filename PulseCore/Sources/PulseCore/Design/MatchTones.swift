import Foundation

/// The two colours a match card is painted in.
///
/// Polymarket gives most teams a colour, from pale gold to near black.
/// White text sits on top, and the two sides have to be told apart, so each
/// colour keeps its hue and is brought to one depth (OKLCH), a colour with
/// no hue becomes slate, and a pair that looks alike gets slate on one side.
public enum MatchTones {
    /// Pulse's own violet, for a match whose teams have no colours.
    public static let house = "5B3FE0"
    /// The neutral side.
    public static let slate = "33333C"

    /// Hex colours, without `#`, for the first and second side.
    public static func pair(_ first: String?, _ second: String?) -> (first: String, second: String) {
        let a = first.flatMap(LCH.init(hex:)), b = second.flatMap(LCH.init(hex:))
        switch (a, b) {
        case (nil, nil):
            return (house, slate)
        case (let a?, nil):
            return a.hasHue ? (a.deep, slate) : (slate, house)
        case (nil, let b?):
            return b.hasHue ? (slate, b.deep) : (house, slate)
        case (let a?, let b?):
            if !a.hasHue && !b.hasHue { return (house, slate) }
            if a.hasHue && b.hasHue && a.hueGap(to: b) < 0.6 { return (a.deep, slate) }
            return (a.hasHue ? a.deep : slate, b.hasHue ? b.deep : slate)
        }
    }

    /// WCAG contrast of white text on a colour.
    public static func whiteContrast(on hex: String) -> Double {
        guard let rgb = LCH.linear(hex) else { return 1 }
        let luminance = 0.2126 * rgb.0 + 0.7152 * rgb.1 + 0.0722 * rgb.2
        return 1.05 / (luminance + 0.05)
    }

    private struct LCH {
        let l: Double, c: Double, h: Double

        static func linear(_ hex: String) -> (Double, Double, Double)? {
            let text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
            guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
            func channel(_ shift: UInt32) -> Double {
                let v = Double((value >> shift) & 0xFF) / 255
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return (channel(16), channel(8), channel(0))
        }

        init?(hex: String) {
            guard let (r, g, b) = Self.linear(hex) else { return nil }
            let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
            let y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
            let z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
            l = 0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z
            let a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z
            let bb = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z
            c = (a * a + bb * bb).squareRoot()
            h = atan2(bb, a)
        }

        var hasHue: Bool { c >= 0.03 }

        func hueGap(to other: LCH) -> Double {
            abs(atan2(sin(h - other.h), cos(h - other.h)))
        }

        /// The same hue at a depth white text reads on.
        var deep: String {
            Self.hex(l: min(0.5, max(0.4, l)), c: min(0.17, max(0.09, c)), h: h)
        }

        static func hex(l: Double, c: Double, h: Double) -> String {
            let a = c * cos(h), b = c * sin(h)
            let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
            let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
            let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
            func byte(_ v: Double) -> Int {
                let clamped = min(max(v, 0), 1)
                let s = clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1 / 2.4) - 0.055
                return Int((s * 255).rounded())
            }
            return String(format: "%02X%02X%02X",
                          byte(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z),
                          byte(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z),
                          byte(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z))
        }
    }
}
