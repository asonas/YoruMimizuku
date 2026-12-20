import XCTest
@testable import YoruMimizukuKit

final class DesignTokensTests: XCTestCase {
    private func hex(_ value: UInt32) -> PaletteColor {
        PaletteColor(
            colorSpace: .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    func testContrastRatioMatchesTheWCAGFormula() {
        XCTAssertEqual(hex(0x000000).contrastRatio(with: hex(0xFFFFFF)), 21, accuracy: 0.01)
        XCTAssertEqual(hex(0x777777).contrastRatio(with: hex(0xFFFFFF)), 4.48, accuracy: 0.01)
    }

    func testTheDefaultsAreThePrototypeTokens() {
        let light = DesignTokens.resolve(dark: false, override: nil)
        let dark = DesignTokens.resolve(dark: true, override: nil)

        XCTAssertEqual(light.content, hex(0xFFFFFF))
        XCTAssertEqual(light.side, hex(0xF5F7FC))
        XCTAssertEqual(light.accent, hex(0x345DCE))
        XCTAssertEqual(light.link, hex(0x274FB3))
        XCTAssertEqual(light.like, hex(0xC02756))
        XCTAssertEqual(light.navSelection, hex(0xDEE8FF))
        XCTAssertEqual(dark.content, hex(0x111521))
        XCTAssertEqual(dark.field, hex(0x22293E))
        XCTAssertEqual(dark.accent, hex(0x98B5FF))
        XCTAssertEqual(dark.repost, hex(0x6DDABF))
        XCTAssertEqual(dark.errorTint, hex(0x392A31))
    }

    /// Small secondary text (handles, times, counts) must stay at or above
    /// WCAG AA's 4.5:1 on the content background in both appearances.
    func testEveryTextTokenReadsAtAAOnTheContentBackground() {
        for dark in [false, true] {
            let tokens = DesignTokens.resolve(dark: dark, override: nil)
            let texts = [
                ("fg", tokens.fg), ("body", tokens.body), ("fg2", tokens.fg2), ("fg3", tokens.fg3),
                ("link", tokens.link), ("like", tokens.like), ("repost", tokens.repost),
            ]
            let backgrounds = [
                ("content", tokens.content), ("side", tokens.side), ("field", tokens.field),
                ("selection", tokens.selection), ("navSelection", tokens.navSelection),
            ]
            for (name, color) in texts {
                for (backgroundName, background) in backgrounds {
                    XCTAssertGreaterThanOrEqual(
                        color.contrastRatio(with: background), 4.5,
                        "\(name) on \(backgroundName) dark=\(dark)"
                    )
                }
            }
        }
    }

    /// Error messages put the error text on its own tinted surface.
    func testErrorTextReadsAtAAOnTheErrorSurface() {
        for dark in [false, true] {
            let tokens = DesignTokens.resolve(dark: dark, override: nil)
            XCTAssertGreaterThanOrEqual(tokens.error.contrastRatio(with: tokens.errorTint), 4.5, "dark=\(dark)")
        }
    }

    /// A randoma11y pair replaces the background and text, lighter color first in
    /// light appearance and darker first in dark; the accent stays the prototype's.
    func testARandoma11yPairIsOrientedByAppearanceAndKeepsTheAccent() {
        let pair = ThemePalette(background: hex(0x1B2A41), text: hex(0xF4E9CD))

        let light = DesignTokens.resolve(dark: false, override: pair)
        let dark = DesignTokens.resolve(dark: true, override: pair)

        XCTAssertEqual(light.content, hex(0xF4E9CD))
        XCTAssertEqual(light.fg, hex(0x1B2A41))
        XCTAssertEqual(dark.content, hex(0x1B2A41))
        XCTAssertEqual(dark.fg, hex(0xF4E9CD))
        XCTAssertEqual(light.accent, hex(0x345DCE))
        XCTAssertEqual(light.body, hex(0x1B2A41))
    }

    /// Badges and selected rows put accentForeground text on the accent fill.
    func testAccentForegroundReadsAtAAOnTheAccentInBothAppearances() {
        for dark in [false, true] {
            let tokens = DesignTokens.resolve(dark: dark, override: nil)
            XCTAssertGreaterThanOrEqual(tokens.accentForeground.contrastRatio(with: tokens.accent), 4.5, "dark=\(dark)")
        }
    }

    /// Display-p3 red is brighter than its sRGB numbers suggest; luminance uses
    /// the p3 primaries so orientation picks the truly lighter color.
    func testDisplayP3LuminanceUsesP3Primaries() {
        let p3Red = PaletteColor(colorSpace: .displayP3, red: 1, green: 0, blue: 0)

        XCTAssertEqual(p3Red.relativeLuminance, 0.2290, accuracy: 0.001)
        XCTAssertGreaterThan(p3Red.relativeLuminance, hex(0x818181).relativeLuminance)
    }
}
