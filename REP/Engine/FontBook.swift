import Foundation
import CoreText
import CoreGraphics

/// Fonts bundled in Resources/Fonts (SIL Open Font License, see OFL.txt).
/// Registered through UIAppFonts in Info.plist.
enum GraphicFont: String {
    case bebas = "BebasNeue-Regular"
    case barlowExtraBoldItalic = "BarlowCondensed-ExtraBoldItalic"
    case spaceGroteskBold = "SpaceGrotesk-Bold"
    case manropeLight = "Manrope-Light"
    case manropeMedium = "Manrope-Medium"
    case archivoSemiBold = "Archivo-SemiBold"
    case archivoExtraBold = "Archivo-ExtraBold"
}

enum FontBook {
    private static var cache: [String: CTFont] = [:]
    private static let lock = NSLock()

    static func font(_ font: GraphicFont, size: CGFloat) -> CTFont {
        let key = "\(font.rawValue)-\(Int(size * 10))"
        lock.lock(); defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        let ct = CTFontCreateWithName(font.rawValue as CFString, size, nil)
        cache[key] = ct
        return ct
    }
}

/// A single line of text measured with Core Text.
struct TextRun {
    let line: CTLine
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat

    init(_ string: String, font: CTFont, color: CGColor, tabularNumbers: Bool = true) {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        if tabularNumbers {
            let features: [[CFString: Any]] = [[
                kCTFontFeatureTypeIdentifierKey: kNumberSpacingType,
                kCTFontFeatureSelectorIdentifierKey: kMonospacedNumbersSelector,
            ]]
            let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: features] as CFDictionary)
            let tabular = CTFontCreateCopyWithAttributes(font, CTFontGetSize(font), nil, descriptor)
            attributes[NSAttributedString.Key(kCTFontAttributeName as String)] = tabular
        }
        let attributed = NSAttributedString(string: string, attributes: attributes)
        line = CTLineCreateWithAttributedString(attributed)
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        width = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        ascent = a
        descent = d
    }

    /// Cap height of the font, for tight vertical layout.
    static func capHeight(_ font: CTFont) -> CGFloat { CTFontGetCapHeight(font) }

    /// Draws with the baseline at `origin` in a top-left (y-down) context.
    func draw(at origin: CGPoint, in ctx: CGContext) {
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
