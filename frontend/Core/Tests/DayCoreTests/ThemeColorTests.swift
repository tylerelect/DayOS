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
        for r in stride(from: 0, through: 255, by: 51) {
            for g in stride(from: 0, through: 255, by: 51) {
                for b in stride(from: 0, through: 255, by: 51) {
                    let color = ThemeColor(red: UInt8(r), green: UInt8(g), blue: UInt8(b))
                    #expect(color.contrast(with: color.usesBlackLabel ? black : white) >= 4.5)
                    #expect(color.readableTint(dark: false).contrast(with: white) >= 5.5)
                    #expect(color.readableTint(dark: true).contrast(with: black) >= 5.5)
                }
            }
        }
    }
}
