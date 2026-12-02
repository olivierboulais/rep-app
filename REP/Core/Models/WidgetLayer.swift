import Foundation
import CoreGraphics

/// A colour that can be stored in a project file.
struct RGBAColor: Codable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    /// `hex` like 0xE4FF57.
    init(hex: UInt32, alpha: Double = 1) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
        a = alpha
    }

    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    func withAlpha(_ alpha: Double) -> RGBAColor { RGBAColor(r: r, g: g, b: b, a: alpha) }

    static let lime = RGBAColor(hex: 0xE4FF57)
    static let white = RGBAColor(hex: 0xFFFFFF)
    static let ink = RGBAColor(hex: 0x17181B)
    static let orange = RGBAColor(hex: 0xFF7A3D)
    static let blue = RGBAColor(hex: 0x5B8CFF)

    static let swatches: [RGBAColor] = [.lime, .white, .orange, .blue]
}

/// The six visual collections from the design. Each one has its own fonts,
/// layout and motion; the app UI never uses these fonts.
enum GraphicsCollection: String, Codable, CaseIterable, Identifiable {
    case editorial, broadcast, performance, minimal, challenge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editorial: return "Editorial"
        case .broadcast: return "Broadcast"
        case .performance: return "Performance"
        case .minimal: return "Minimal"
        case .challenge: return "Challenge"
        }
    }
}

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case repCounter, countdown, stopwatch, weight, text, progressBar, challengeCard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .repCounter: return "Rep counter"
        case .countdown: return "Countdown"
        case .stopwatch: return "Stopwatch"
        case .weight: return "Weight"
        case .text: return "Text"
        case .progressBar: return "Progress bar"
        case .challengeCard: return "Challenge card"
        }
    }
}

/// Position, size and rotation in normalized canvas space.
/// `center` is 0...1 on both axes (top-left origin). `scale` 1 is the
/// widget's designed size on a 1080x1920 canvas.
struct NormPoint: Codable, Hashable {
    var x: Double
    var y: Double
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

struct LayerTransform: Codable, Hashable {
    var center = NormPoint(x: 0.5, y: 0.5)
    var scale: Double = 1
    var rotation: Double = 0 // radians
}

/// When the widget is visible, in seconds from the start of the video.
struct WidgetTiming: Codable, Hashable {
    var start: Double = 0
    var end: Double? = nil // nil = until the end of the video
}

/// What the widget shows. Every number comes from the user: typed values,
/// rep marks placed at the playhead, or durations they set. Nothing is inferred.
struct WidgetData: Codable, Hashable {
    var label: String = "REPS"
    var target: Int? = nil
    /// Times (seconds) at which the user tapped "Mark rep at playhead". Kept sorted.
    var repMarks: [Double] = []
    /// A typed result used when there are no rep marks (e.g. Quick Create).
    var manualValue: Double? = nil
    var countdownDuration: Double = 60
    var unit: String = ""
    var text: String = ""
    var headline: String = "YOUR TURN."

    mutating func addMark(at time: Double) {
        repMarks.append(max(0, time))
        repMarks.sort()
    }

    mutating func removeLastMark(before time: Double) {
        if let index = repMarks.lastIndex(where: { $0 <= time + 0.0001 }) {
            repMarks.remove(at: index)
        }
    }
}

struct WidgetLayer: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: WidgetKind
    var transform = LayerTransform()
    var data = WidgetData()
    var timing = WidgetTiming()
    /// nil = use the project's collection.
    var collection: GraphicsCollection? = nil
    /// nil = use the project's accent colour.
    var color: RGBAColor? = nil
    var opacity: Double = 1
    var zIndex: Int = 0
    var isVisible = true
    var isLocked = false
}
