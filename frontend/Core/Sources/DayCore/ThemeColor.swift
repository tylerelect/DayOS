import Foundation

/// Opaque sRGB appearance preference. Never included in synchronized records.
public struct ThemeColor: Equatable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red; self.green = green; self.blue = blue
    }

    public init?(hex: String) {
        let bytes = Array(hex.utf8)
        guard bytes.count == 7, bytes.first == 35,
              bytes.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let number = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: UInt8((number >> 16) & 255), green: UInt8((number >> 8) & 255), blue: UInt8(number & 255))
    }

    public var hex: String { String(format: "#%02X%02X%02X", Int(red), Int(green), Int(blue)) }
    public static let ocean = ThemeColor(red: 23, green: 126, blue: 121)
    public static let presets: [(name: String, color: ThemeColor)] = [
        ("Red", .init(red: 220, green: 38, blue: 38)), ("Orange", .init(red: 234, green: 88, blue: 12)),
        ("Yellow", .init(red: 234, green: 179, blue: 8)), ("Green", .init(red: 22, green: 163, blue: 74)),
        ("Blue", .init(red: 37, green: 99, blue: 235)), ("Indigo", .init(red: 79, green: 70, blue: 229)),
        ("Violet", .init(red: 147, green: 51, blue: 234)), ("Ocean", ocean),
        ("Slate", .init(red: 47, green: 54, blue: 69)), ("Midnight", .init(red: 15, green: 23, blue: 42)),
        ("Frost", .init(red: 229, green: 238, blue: 244))
    ]

    /// WCAG sRGB relative luminance (not an arithmetic RGB average).
    public var luminance: Double {
        func linear(_ byte: UInt8) -> Double {
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
    public var usesBlackLabel: Bool { (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) }
    public func contrast(with other: ThemeColor) -> Double {
        (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
    }

    /// Native text/icon controls need contrast against the surface, not the fill.
    /// Preserve the chosen fill separately and nudge only the foreground tint.
    public func readableTint(dark: Bool) -> ThemeColor {
        // Use representative grouped surfaces as well as the base background.
        // Pure black/white alone overestimates contrast on cards and form sections.
        let surfaces: [ThemeColor] = dark ? [
            .init(red: 0, green: 0, blue: 0),       // #000000: base
            .init(red: 28, green: 28, blue: 30),    // #1C1C1E: grouped
            .init(red: 44, green: 44, blue: 46)     // #2C2C2E: elevated grouped
        ] : [
            .init(red: 255, green: 255, blue: 255), // #FFFFFF: base
            .init(red: 242, green: 242, blue: 247), // #F2F2F7: grouped
            .init(red: 229, green: 229, blue: 234)  // #E5E5EA: secondary surface
        ]
        let target = dark ? 255.0 : 0.0
        for step in 0...100 {
            let fraction = Double(step) / 100
            func mix(_ byte: UInt8) -> UInt8 { UInt8((Double(byte) + (target - Double(byte)) * fraction).rounded()) }
            let candidate = ThemeColor(red: mix(red), green: mix(green), blue: mix(blue))
            // Require the existing 5.5:1 safety margin on every reference surface.
            // Return the first passing tint to minimize changes to the user's hue.
            if surfaces.allSatisfy({ candidate.contrast(with: $0) >= 5.5 }) { return candidate }
        }
        return dark ? .init(red: 255, green: 255, blue: 255) : .init(red: 0, green: 0, blue: 0)
    }
}
