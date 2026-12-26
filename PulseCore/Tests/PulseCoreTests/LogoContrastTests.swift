import XCTest
@testable import PulseCore

final class LogoContrastTests: XCTestCase {
    private typealias Pixel = (UInt8, UInt8, UInt8)
    private let size = 20

    /// A square logo on a transparent page: `fill` inside, `border` two
    /// pixels wide around it, `accent` in a block in the middle.
    private func logo(_ fill: Pixel, border: Pixel? = nil, accent: Pixel? = nil, inset: Int = 4) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        for y in inset..<(size - inset) {
            for x in inset..<(size - inset) {
                let depth = min(x - inset, y - inset, size - inset - 1 - x, size - inset - 1 - y)
                var p = fill
                if let border, depth < 2 { p = border }
                if let accent, (9...10).contains(x), (8...11).contains(y) { p = accent }
                let i = (y * size + x) * 4
                bytes[i] = p.0; bytes[i + 1] = p.1; bytes[i + 2] = p.2; bytes[i + 3] = 255
            }
        }
        return bytes
    }

    private func vanishes(_ bytes: [UInt8]) -> Bool {
        LogoContrast.vanishesOnDark(rgba: bytes, width: size, height: size)
    }

    func testBlackLogosVanishOnDark() {
        XCTAssertTrue(vanishes(logo((0, 0, 0))))
        XCTAssertTrue(vanishes(logo((35, 35, 38))))
    }

    func testAColourAccentStillCountsAsABlackLogo() {
        XCTAssertTrue(vanishes(logo((0, 0, 0), accent: (255, 150, 0))))
    }

    func testLogosThatAlreadyShowAreLeftAlone() {
        XCTAssertFalse(vanishes(logo((200, 20, 30))))
        // White logos and mostly white flags are never redrawn.
        XCTAssertFalse(vanishes(logo((255, 255, 255))))
        XCTAssertFalse(vanishes(logo((255, 255, 255), accent: (190, 0, 40))))
        // A black crest with a light or coloured outline.
        XCTAssertFalse(vanishes(logo((0, 0, 0), border: (255, 255, 255))))
        XCTAssertFalse(vanishes(logo((0, 0, 0), border: (220, 60, 30))))
        // A picture that fills its frame, black or not.
        XCTAssertFalse(vanishes(logo((0, 0, 0), inset: 0)))
    }

    func testEmptyOrShortDataIsNotALogo() {
        XCTAssertFalse(vanishes([UInt8](repeating: 0, count: size * size * 4)))
        XCTAssertFalse(LogoContrast.vanishesOnDark(rgba: [0, 0], width: 10, height: 10))
        XCTAssertFalse(LogoContrast.vanishesOnDark(rgba: [], width: 0, height: 0))
        XCTAssertEqual(LogoContrast.flipped(rgba: []), [])
    }

    func testFlippingSwapsBlackAndWhiteButKeepsColourAndShape() {
        let out = LogoContrast.flipped(rgba: [0, 0, 0, 255, 255, 255, 255, 255, 255, 150, 0, 255, 0, 0, 0, 0])
        XCTAssertEqual(out, [255, 255, 255, 255, 0, 0, 0, 255, 255, 150, 0, 255, 0, 0, 0, 0])
    }

    func testSoftEdgesStayPremultiplied() {
        // Half-covered black becomes half-covered white: no channel above alpha.
        XCTAssertEqual(LogoContrast.flipped(rgba: [0, 0, 0, 128]), [128, 128, 128, 128])
        XCTAssertEqual(LogoContrast.flipped(rgba: [128, 128, 128, 128]), [0, 0, 0, 128])
    }

    // MARK: Dark and same-colour logos

    private func dim(_ bytes: [UInt8]) -> Bool { LogoContrast.isDimOnDark(rgba: bytes, width: size, height: size) }

    func testDarkLogosAreDimButColourfulOnesAreNot() {
        // The Champions League's navy and the Primeira Liga's.
        XCTAssertTrue(dim(logo((22, 52, 110))))
        XCTAssertTrue(dim(logo((38, 44, 88))))
        XCTAssertFalse(dim(logo((200, 20, 30))))
        XCTAssertFalse(dim(logo((22, 52, 110), border: (255, 255, 255))))
        XCTAssertFalse(dim(logo((22, 52, 110), inset: 0)), "a picture with its own background")
        XCTAssertFalse(dim([]))
    }

    func testLiftingKeepsTheHueAndTheShape() {
        let out = LogoContrast.lifted(rgba: [20, 50, 110, 255, 0, 0, 0, 0], by: 0.6)
        XCTAssertEqual(out, [161, 173, 197, 255, 0, 0, 0, 0])
    }

    func testALogoOfOneColourIsLostOnlyOnThatColour() throws {
        let red = try XCTUnwrap(LogoContrast.onlyColour(rgba: logo((200, 16, 46)), width: size, height: size))
        XCTAssertTrue(LogoContrast.blends(red, intoHex: "B02A2A"))
        XCTAssertTrue(LogoContrast.blends(red, intoHex: "#B02A2A"))
        XCTAssertFalse(LogoContrast.blends(red, intoHex: "1F5FA8"))
        XCTAssertFalse(LogoContrast.blends(red, intoHex: "nonsense"))
        XCTAssertNil(LogoContrast.onlyColour(rgba: logo((200, 16, 46), border: (255, 255, 255)), width: size, height: size))
    }
}
