import Testing
@testable import DayCore

struct ThemeColorTests {
    @Test func presetsAndHexRoundTrip() throws {
        #expect(ThemeColor.presets.count == 11)
        #expect(ThemeColor.presets.prefix(7).map { $0.name } == ["Red", "Orange", "Yellow", "Green", "Blue", "Indigo", "Violet"])
        for preset in ThemeColor.presets { #expect(ThemeColor(hex: preset.color.hex) == preset.color) }
        #expect(ThemeColor(hex: "#aBc123")?.hex == "#ABC123")
        #expect(ThemeColor(hex: "#000000")?.usesBlackLabel == false)
        #expect(ThemeColor(hex: "#FFFFFF")?.usesBlackLabel == true)
        for invalid in ["red", "#fff", "#12345678", "#123456\n", "#-00000", "#Ｇ00000", "#12345G"] {
            #expect(ThemeColor(hex: invalid) == nil)
        }
    }
    @Test func contrastForCustomColors() {
        let black = ThemeColor(red: 0, green: 0, blue: 0), white = ThemeColor(red: 255, green: 255, blue: 255)
        // Independent fixtures: include grouped surfaces, not only pure black and white.
        let darkSurfaces = [black, ThemeColor(red: 28, green: 28, blue: 30), ThemeColor(red: 44, green: 44, blue: 46)]
        let lightSurfaces = [white, ThemeColor(red: 242, green: 242, blue: 247), ThemeColor(red: 229, green: 229, blue: 234)]
        for r in stride(from: 0, through: 255, by: 51) {
            for g in stride(from: 0, through: 255, by: 51) {
                for b in stride(from: 0, through: 255, by: 51) {
                    let color = ThemeColor(red: UInt8(r), green: UInt8(g), blue: UInt8(b))
                    #expect(color.contrast(with: color.usesBlackLabel ? black : white) >= 4.5)
                    let lightTint = color.readableTint(dark: false), darkTint = color.readableTint(dark: true)
                    for surface in lightSurfaces { #expect(lightTint.contrast(with: surface) >= 5.5) }
                    for surface in darkSurfaces { #expect(darkTint.contrast(with: surface) >= 5.5) }
                }
            }
        }
    }
    @Test func blackTintOnDarkGroupedCard() throws {
        let black = try #require(ThemeColor(hex: "#000000"))
        let card = try #require(ThemeColor(hex: "#2C2C2E"))
        let oldTint = try #require(ThemeColor(hex: "#858585"))
        #expect(oldTint.contrast(with: card) < 4.5)
        #expect(black.readableTint(dark: true).contrast(with: card) >= 5.5)
        #expect(black.hex == "#000000")
        #expect(black.readableTint(dark: false) == black)
        let white = try #require(ThemeColor(hex: "#FFFFFF"))
        #expect(white.readableTint(dark: true) == white)
    }
}
