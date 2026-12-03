import SwiftUI
import DayCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension ThemeColor {
    var swiftUIColor: Color { Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255) }
    var labelColor: Color { usesBlackLabel ? .black : .white }

    /// Convert the system color picker to opaque sRGB, clamping wide-gamut colors.
    init?(color: Color) {
        #if os(iOS)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        #elseif os(macOS)
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = rgb.redComponent, g = rgb.greenComponent, b = rgb.blueComponent
        #endif
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
        guard r.isFinite, g.isFinite, b.isFinite else { return nil }
        self.init(red: byte(r), green: byte(g), blue: byte(b))
    }
}

/// A single locally persisted choice is shared by the native root and Settings.
struct ThemeSettings: View {
    @AppStorage("dayos.themeColor") private var stored = ThemeColor.ocean.hex
    @State private var hexDraft = ""
    @State private var error: String?
    private var color: ThemeColor { ThemeColor(hex: stored) ?? .ocean }

    var body: some View {
        Section("Theme color") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 12)], spacing: 12) {
                ForEach(ThemeColor.presets.indices, id: \.self) { index in
                    let preset = ThemeColor.presets[index]
                    Button { choose(preset.color) } label: {
                        VStack(spacing: 5) {
                            Text(preset.name)
                                .font(.caption.weight(.semibold))
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity)
                                .foregroundStyle(preset.color.labelColor)
                                .background(preset.color.swiftUIColor, in: RoundedRectangle(cornerRadius: 8))
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.25)) }
                            Text(color == preset.color ? "Selected" : " ").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.name)
                    .accessibilityAddTraits(color == preset.color ? .isSelected : [])
                }
            }
            ColorPicker("Custom color", selection: Binding(get: { color.swiftUIColor }, set: { value in
                if let newColor = ThemeColor(color: value) { choose(newColor) }
                else { error = "Could not convert that color to RGB." }
            }), supportsOpacity: false)
            TextField("Hex color (#RRGGBB)", text: $hexDraft)
                .autocorrectionDisabled()
                .onSubmit(applyHex)
            Button("Apply color", action: applyHex)
            Button("Reset to Ocean") { choose(.ocean) }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Text("Button preview")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(color.labelColor)
                .background(color.swiftUIColor, in: RoundedRectangle(cornerRadius: 10))
            Text("Saved on this device. Filled buttons use the selected color; text and icon controls adjust for readability in light and dark mode. Warning colors stay unchanged.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { hexDraft = color.hex }
        .onChange(of: stored) { _, _ in hexDraft = color.hex }
    }

    private func choose(_ value: ThemeColor) {
        stored = value.hex; hexDraft = value.hex; error = nil
    }
    private func applyHex() {
        guard let value = ThemeColor(hex: hexDraft.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = "Enter a six-digit hex color, for example #A855F7."; return
        }
        choose(value)
    }
}

/// Explicit fill and contrasting label for primary actions, including light custom colors.
struct ThemePrimaryButtonStyle: ButtonStyle {
    @AppStorage("dayos.themeColor") private var stored = ThemeColor.ocean.hex
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let color = ThemeColor(hex: stored) ?? .ocean
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.vertical, 6)
            .foregroundStyle(color.labelColor)
            .background(color.swiftUIColor, in: RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

/// Read the scene's actual appearance rather than the App-level environment.
struct ThemeTint: ViewModifier {
    @AppStorage("dayos.themeColor") private var stored = ThemeColor.ocean.hex
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.tint((ThemeColor(hex: stored) ?? .ocean).readableTint(dark: scheme == .dark).swiftUIColor)
    }
}
