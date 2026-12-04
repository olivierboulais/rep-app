import SwiftUI

/// v5 tokens: black, quiet greys, one cream for actions (design canvas, Dec 4).
enum Theme {
    static let background = Color.black
    static let text = Color(hex: 0xF2F2F2)
    static let secondary = Color(hex: 0x8E8E8E)
    static let soft = Color(hex: 0xC9C9C9)
    static let rule = Color(hex: 0x2C2C2C)
    static let outline = Color(hex: 0x4A4A4A)
    static let cream = Color(hex: 0xECEAE4)
    static let ink = Color(hex: 0x0A0A0A)
    static let sheet = Color(hex: 0x141414)
    static let bone = Color(hex: 0xF6EFE2)
    static let record = Color(hex: 0xD93A2B)
    static let guide = Color(hex: 0xE8A33D)

    static let strength = Color(hex: 0xC8955A)
    static let cardio = Color(hex: 0x8FA3C2)
    static let mobility = Color(hex: 0xA9B494)
}

/// Interface type: Inter Tight. JetBrains Mono only for numbers in graphics.
/// No letter-spacing anywhere.
enum AppFont {
    static func ui(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        switch weight {
        case .light: return .custom("InterTight-Light", size: size)
        case .regular: return .custom("InterTight-Regular", size: size)
        case .medium: return .custom("InterTight-Medium", size: size)
        }
    }
    static func mono(_ size: CGFloat, light: Bool = false) -> Font {
        .custom(light ? "JetBrainsMono-Light" : "JetBrainsMono-Regular", size: size).monospacedDigit()
    }
    enum Weight { case light, regular, medium }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    init(_ rgba: RGBAColor) {
        self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }
}
