import Foundation
import CoreGraphics

/// What a widget shows at one moment. Produced only from the layer and the
/// video timestamp, never from a wall clock, so preview, scrubbing and
/// export all agree (PRD §9, §26).
struct WidgetDisplay: Equatable {
    var primary: String          // "24", "0:41", "100"
    var secondary: String?       // "/32"
    var label: String            // "REPS"
    var progress: Double?        // 0...1 when the widget has a goal
}

enum WidgetEvaluator {

    static func isVisible(_ layer: WidgetLayer, at time: Double) -> Bool {
        guard layer.isVisible else { return false }
        if time < layer.timing.start - 0.0001 { return false }
        if let end = layer.timing.end, time > end + 0.0001 { return false }
        return true
    }

    /// Number of rep marks at or before `time`.
    static func repCount(marks: [Double], at time: Double) -> Int {
        // Marks are sorted; binary search for the first mark after `time`.
        var low = 0, high = marks.count
        while low < high {
            let mid = (low + high) / 2
            if marks[mid] <= time + 0.0001 { low = mid + 1 } else { high = mid }
        }
        return low
    }

    static func countdownRemaining(duration: Double, start: Double, at time: Double) -> Double {
        max(0, min(duration, duration - (time - start)))
    }

    static func stopwatchElapsed(start: Double, at time: Double) -> Double {
        max(0, time - start)
    }

    /// "0:41", "1:05", "12:40". Countdowns round up so "0:01" shows until it hits zero.
    static func clock(_ seconds: Double, roundUp: Bool = false) -> String {
        let total = max(0, Int(roundUp ? seconds.rounded(.up) : seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Shown where a result hasn't been entered yet.
    static let placeholder = "–"

    static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    static func display(for layer: WidgetLayer, at time: Double, mediaDuration: Double) -> WidgetDisplay {
        let data = layer.data
        switch layer.kind {
        case .repCounter, .challengeCard:
            let value: Double
            if data.repMarks.isEmpty {
                // No marks and nothing typed yet: show a dash, never a made-up number.
                guard let manual = data.manualValue else {
                    return WidgetDisplay(primary: placeholder, secondary: data.target.map { "/\($0)" },
                                         label: data.label, progress: data.target == nil ? nil : 0)
                }
                value = manual
            } else {
                value = Double(repCount(marks: data.repMarks, at: time))
            }
            let progress = data.target.map { $0 > 0 ? min(1, value / Double($0)) : 0 }
            return WidgetDisplay(primary: number(value),
                                 secondary: data.target.map { "/\($0)" },
                                 label: data.label,
                                 progress: progress)

        case .countdown:
            let remaining = countdownRemaining(duration: data.countdownDuration, start: layer.timing.start, at: time)
            let progress = data.countdownDuration > 0 ? 1 - remaining / data.countdownDuration : 0
            return WidgetDisplay(primary: clock(remaining, roundUp: true), secondary: nil, label: data.label, progress: progress)

        case .stopwatch:
            let elapsed = stopwatchElapsed(start: layer.timing.start, at: time)
            return WidgetDisplay(primary: clock(elapsed), secondary: nil, label: data.label, progress: nil)

        case .weight:
            return WidgetDisplay(primary: data.manualValue.map(number) ?? placeholder, secondary: data.unit.isEmpty ? nil : data.unit.uppercased(),
                                 label: data.label, progress: nil)

        case .text:
            return WidgetDisplay(primary: data.text, secondary: nil, label: data.label, progress: nil)

        case .progressBar:
            let end = layer.timing.end ?? mediaDuration
            let span = max(0.001, end - layer.timing.start)
            let p = min(1, max(0, (time - layer.timing.start) / span))
            return WidgetDisplay(primary: "", secondary: nil, label: data.label, progress: p)
        }
    }
}

/// Converts between normalized canvas space (0...1, top-left origin) and points.
enum CanvasGeometry {
    static func toPoints(_ p: NormPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: p.x * size.width, y: p.y * size.height)
    }

    static func toNormalized(_ p: CGPoint, in size: CGSize) -> NormPoint {
        guard size.width > 0, size.height > 0 else { return NormPoint(x: 0.5, y: 0.5) }
        return NormPoint(x: Double(p.x / size.width), y: Double(p.y / size.height))
    }

    /// Scale factor from the 1080x1920 design space to a canvas of `size`.
    static func unit(for size: CGSize) -> CGFloat { size.height / 1920 }

    /// Largest 9:16 rect that fits `container`, centered.
    static func fit(ratio: CGFloat, in container: CGSize) -> CGSize {
        guard container.width > 0, container.height > 0 else { return .zero }
        if container.width / container.height > ratio {
            return CGSize(width: container.height * ratio, height: container.height)
        }
        return CGSize(width: container.width, height: container.width / ratio)
    }

    /// Snaps a normalized x or y to the centre line when within `threshold`.
    static func snap(_ value: Double, to target: Double = 0.5, threshold: Double = 0.015) -> (value: Double, snapped: Bool) {
        abs(value - target) < threshold ? (target, true) : (value, false)
    }
}
