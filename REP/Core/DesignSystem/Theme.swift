import SwiftUI

/// Tokens from the design canvas ("Visual style adopted", Dec 2).
enum Theme {
    static let background = Color(hex: 0x17181B)
    static let card = Color(hex: 0x26272B)
    static let raised = Color(hex: 0x323338)
    static let deepest = Color(hex: 0x0E0F11)
    static let frame = Color(hex: 0x202125)
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: 0xA3A4AB)
    static let lime = Color(hex: 0xE4FF57)
    static let ink = Color(hex: 0x17181B)

    static let cardRadius: CGFloat = 28
    static let rowRadius: CGFloat = 22
}

/// App interface type: Manrope only, "Minimal" style.
/// Large numbers and titles Light, labels and buttons Medium, body Regular.
/// No letter-spacing. Graphics fonts never appear in the interface.
enum AppFont {
    static func title(_ size: CGFloat = 28) -> Font { .custom("Manrope-Light", size: size) }
    static func number(_ size: CGFloat = 36) -> Font { .custom("Manrope-Light", size: size).monospacedDigit() }
    static func label(_ size: CGFloat = 16) -> Font { .custom("Manrope-Medium", size: size) }
    static func body(_ size: CGFloat = 15) -> Font { .custom("Manrope-Regular", size: size) }
    static func caption(_ size: CGFloat = 12) -> Font { .custom("Manrope-Regular", size: size) }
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
