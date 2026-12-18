import XCTest
@testable import PulseCore

/// Onboarding's pastels must keep every text colour drawn on them readable.
final class PastelTests: XCTestCase {

    private func rgb(_ hex: String) -> (Double, Double, Double) {
        let v = Int(hex, radix: 16)!
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    private func luminance(_ c: (Double, Double, Double)) -> Double {
        func lin(_ x: Double) -> Double { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2)
    }

    private func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// `over` blended onto `ground` at `alpha`, as the screen composites it.
    private func blend(_ over: (Double, Double, Double), _ ground: (Double, Double, Double), _ alpha: Double)
        -> (Double, Double, Double) {
        (over.0 * alpha + ground.0 * (1 - alpha), over.1 * alpha + ground.1 * (1 - alpha), over.2 * alpha + ground.2 * (1 - alpha))
    }

    func testTextOnEveryPastelMeetsAA() {
        let ink = rgb(Pastel.inkHex)
        let accent = rgb("5B3FE6")
        XCTAssertEqual(Pastel.hex.count, 5, "one ground per onboarding step")
        for hex in Pastel.hex {
            let ground = rgb(hex)
            XCTAssertGreaterThanOrEqual(contrast(ink, ground), 4.5, "ink on \(hex)")
            XCTAssertGreaterThanOrEqual(contrast(blend(ink, ground, Pastel.secondaryOpacity), ground), 4.5, "secondary ink on \(hex)")
            XCTAssertGreaterThanOrEqual(contrast(accent, ground), 4.5, "accent on \(hex)")
        }
    }

    /// Green and red mean Yes and No, so no ground may lean either way.
    func testNoPastelIsGreenOrRed() {
        for hex in Pastel.hex {
            let (r, g, b) = rgb(hex)
            let max = Swift.max(r, g, b), min = Swift.min(r, g, b)
            guard max - min > 0.02 else { continue }
            var hue: Double
            if max == r { hue = 60 * ((g - b) / (max - min)) } else if max == g { hue = 60 * ((b - r) / (max - min) + 2) } else { hue = 60 * ((r - g) / (max - min) + 4) }
            if hue < 0 { hue += 360 }
            XCTAssertFalse((90...160).contains(hue), "\(hex) reads green (hue \(Int(hue)))")
            XCTAssertFalse(hue < 12 || hue > 345, "\(hex) reads red (hue \(Int(hue)))")
        }
    }
}
