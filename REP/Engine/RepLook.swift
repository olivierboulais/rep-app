import Foundation
import CoreGraphics
import CoreText

// MARK: - Model

/// The three graphic styles (design canvas F13).
extension LookStyle {
    /// Styles that come with REP Pro.
    var isPro: Bool { self == .bold || self == .bar || self == .tally }
}

enum LookStyle: String, Codable, CaseIterable, Identifiable {
    case quiet, ring, bold, bar, tally, challenge

    var id: String { rawValue }
    var title: String {
        switch self {
        case .quiet: return "Quiet"
        case .ring: return "Ring"
        case .bold: return "Bold"
        case .bar: return "Bar"
        case .tally: return "Tally"
        case .challenge: return "Challenge"
        }
    }
    /// Styles for any video; Challenge needs someone else's result.
    static let everyday: [LookStyle] = [.quiet, .ring, .bold, .bar, .tally]
    static func available(forChallenge: Bool) -> [LookStyle] { forChallenge ? everyday + [.challenge] : everyday }
}

/// What the number measures.
enum LookUnit: String, Codable, CaseIterable, Identifiable {
    case sec, reps, kg, lb

    var id: String { rawValue }
    /// Word shown next to the number in the interface ("30 sec").
    var short: String { rawValue }
    /// Word drawn in the graphic.
    var graphicLabel: String {
        switch self {
        case .sec: return "SEC LEFT"
        case .reps: return "REPS"
        case .kg: return "KG"
        case .lb: return "LB"
        }
    }
    /// Step for the − and + buttons.
    var step: Double {
        switch self {
        case .sec: return 5
        case .reps: return 1
        case .kg: return 2.5
        case .lb: return 5
        }
    }
    var isTimed: Bool { self == .sec }
}

enum LabelMode: String, Codable, CaseIterable, Identifiable {
    case exercise, custom, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .exercise: return "Exercise"
        case .custom: return "Custom"
        case .none: return "None"
        }
    }
}

/// How the graphic looks and where it sits. Saved with a project and in templates.
/// Position is the top-left of the graphic, normalized to the 9:16 canvas.
struct RepLook: Codable, Hashable {
    var style: LookStyle = .quiet
    var color: RGBAColor = RGBAColor(hex: 0xF2F2F2)
    var x: Double = 0.056
    var y: Double = 0.72
    var scale: Double = 1
    var labelMode: LabelMode = .exercise
    var customLabel: String = ""
    /// Optional so projects saved before it existed still open.
    var backdropSetting: Backdrop? = nil

    /// What sits behind the graphic to keep it readable on busy footage.
    enum Backdrop: String, Codable, CaseIterable, Identifiable {
        case none, shadow, panel
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: return "None"
            case .shadow: return "Shadow"
            case .panel: return "Panel"
            }
        }
    }
    var backdrop: Backdrop {
        get { backdropSetting ?? .shadow }
        set { backdropSetting = newValue }
    }

    static let palette: [(name: String, color: RGBAColor)] = [
        ("Bone", RGBAColor(hex: 0xF2F2F2)),
        ("Ochre", RGBAColor(hex: 0xC8955A)),
        ("Slate", RGBAColor(hex: 0x8FA3C2)),
        ("Sage", RGBAColor(hex: 0xA9B494)),
        ("Black", RGBAColor(hex: 0x111111)),
    ]

    /// Dark graphics get light shadows and panels.
    var isDark: Bool { 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b < 0.35 }

    var colorName: String {
        Self.palette.first { $0.color == color }?.name ?? "Custom"
    }
}

/// The performance shown by the graphic. Values only ever come from the
/// person, or from a detection they confirmed (PRD §9: never fabricate).
struct RepResult: Codable, Hashable {
    var exercise: String = "Battle ropes"
    var value: Double = 30
    var unit: LookUnit = .sec
    /// Optional weight lifted, shown with reps ("25 reps · 35 lb").
    var load: Double? = nil
    /// Timed sets: count up (holds: 0 → 47) instead of down. Optional so
    /// older projects still open; nil means count down.
    var countUp: Bool? = nil
    var loadUnit: LookUnit? = nil
    /// Timed efforts: when the effort starts and ends in the clip.
    var activeStart: Double? = nil
    var activeEnd: Double? = nil
    /// Reps: when each rep finishes in the clip. Empty means a typed total,
    /// drawn as a static number.
    var repTimes: [Double] = []
    /// Set when answering or attempting a challenge.
    var senderName: String? = nil
    var senderValue: Double? = nil
    var challengeID: String? = nil
    /// True once the person accepted a detected number.
    var confirmed = false

    var valueText: String { LookEvaluator.format(value, unit: unit) }
    var loadText: String? {
        guard unit == .reps, let load, load > 0 else { return nil }
        return LookEvaluator.format(load, unit: .kg) + " " + (loadUnit ?? .lb).short
    }
    var summary: String { valueText + " " + unit.short + (loadText.map { " · " + $0 } ?? "") }
    /// The small word under the number: "REPS", or "REPS · 35 LB".
    var graphicLabel: String {
        if unit == .sec && countUp == true { return "SEC" }
        return unit.graphicLabel + (loadText.map { " · " + $0.uppercased() } ?? "")
    }
}

/// A saved look the person can reuse (PRD §20).
struct LookTemplate: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var look: RepLook
    var createdAt = Date()
}

// MARK: - Rep marks

/// Keeps a set's rep ticks, count and pace in agreement when the person
/// corrects the count by one.
enum RepMarks {
    /// Typical time between reps.
    static func typicalGap(_ t: [Double]) -> Double? {
        let gaps = zip(t.dropFirst(), t).map { $0 - $1 }.filter { $0 > 0 }.sorted()
        return gaps.isEmpty ? nil : gaps[gaps.count / 2]
    }

    /// Adds one rep where one was most likely missed: in a gap about two
    /// reps long, else one rep before the first or after the last,
    /// whichever side of the clip has room, else in the widest gap.
    static func adding(to marks: [Double], duration: Double) -> [Double] {
        let t = marks.sorted()
        guard let first = t.first, let last = t.last else { return [duration / 2] }
        let g = typicalGap(t) ?? min(2, max(0.5, duration / 4))
        let gaps = zip(t.dropFirst(), t).map { ($1, $0 - $1) }   // (start, length)
        let widest = gaps.max { $0.1 < $1.1 }
        if let w = widest, w.1 > 1.5 * g { return (t + [w.0 + w.1 / 2]).sorted() }
        // A rep before the first needs room for the rep itself, so a full gap before it.
        let roomBefore = first - g, roomAfter = duration - last
        if roomAfter >= g || roomBefore >= g {
            return roomAfter >= roomBefore ? t + [min(last + g, duration)] : [first - g] + t
        }
        if let w = widest { return (t + [w.0 + w.1 / 2]).sorted() }
        return (t + [(last + duration) / 2]).sorted()
    }

    /// Pace (reps a minute) and set time, once there are two ticks that
    /// match the count.
    static func stats(_ r: RepResult) -> (perMinute: Int, setTime: Double)? {
        let t = r.repTimes.sorted()
        guard r.unit == .reps, t.count >= 2, Int(r.value) == t.count,
              let first = t.first, let last = t.last, last > first else { return nil }
        let gap = (last - first) / Double(t.count - 1)
        // The first rep starts about one rep before its tick.
        return (Int((60 / gap).rounded()), last - first + gap)
    }
}

// MARK: - Evaluation

/// Pure functions from (result, time) to what the graphic shows. Shared by
/// preview and export so both draw the same number at the same timestamp.
enum LookEvaluator {
    static func value(_ r: RepResult, at t: Double) -> Double {
        switch r.unit {
        case .sec where r.countUp == true:
            // Holds: count the seconds held, stop at the total.
            let start = r.activeStart ?? 0
            if t < start { return 0 }
            if let end = r.activeEnd, t >= end { return r.value }
            return min(r.value, (t - start).rounded(.down))
        case .sec:
            let start = r.activeStart ?? 0
            if t < start { return r.value }
            if let end = r.activeEnd, t >= end { return 0 }
            return max(0, (r.value - (t - start)).rounded(.up))
        case .reps:
            // A typed total shows from the moment the counter starts; 0 before.
            if r.repTimes.isEmpty { return t < (r.activeStart ?? 0) ? 0 : r.value }
            let n = r.repTimes.filter { $0 <= t }.count
            // The person's total wins: fewer reps stop early; extra reps
            // (the count missed some) land at the last mark.
            if Double(n) >= r.value { return r.value }
            if n == r.repTimes.count { return r.value }
            return Double(n)
        case .kg, .lb:
            return r.value
        }
    }

    /// 0…1 for the ring.
    static func progress(_ r: RepResult, at t: Double) -> Double {
        guard r.value > 0 else { return 0 }
        return min(1, max(0, value(r, at: t) / r.value))
    }

    static func format(_ v: Double, unit: LookUnit) -> String {
        if v.rounded() == v { return String(Int(v)) }
        return String(format: "%.1f", v)
    }

    static func tag(_ look: RepLook, _ r: RepResult) -> String? {
        switch look.labelMode {
        case .none: return nil
        case .exercise:
            let s = r.exercise.trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? nil : s.uppercased()
        case .custom:
            let s = look.customLabel.trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? nil : s.uppercased()
        }
    }

    /// Unscaled size of the graphic in reference points (360-wide canvas).
    /// The graphic's real size in reference points (360-wide canvas), measured
    /// from its text so the drag box hugs it and it sits flush in corners.
    static func referenceSize(_ look: RepLook, _ r: RepResult) -> CGSize {
        // The widest number the clip will show: the total, or the starting count.
        let shown = max(r.value, r.senderValue ?? 0, r.unit == .sec ? r.value : 0)
        let value = format(shown, unit: r.unit)
        let lab = FontBook.named("JetBrainsMono-Regular", size: 11)
        func w(_ s: String, _ f: CTFont, tab: Bool = true) -> CGFloat { TextRun(s, font: f, color: CGColor(gray: 1, alpha: 1), tabularNumbers: tab).width }
        let labW = w(r.graphicLabel, lab, tab: false)
        let labCap = TextRun.capHeight(lab)
        var size: CGSize
        switch look.style {
        case .quiet:
            let f = FontBook.named("JetBrainsMono-Light", size: 64)
            let cap = TextRun.capHeight(f)
            size = CGSize(width: max(w(value, f) - 2, 34, labW), height: cap + 12 + 8 + labCap)
        case .ring:
            size = CGSize(width: 96, height: 96)
        case .challenge:
            let f = FontBook.named("JetBrainsMono-Light", size: 48)
            let sv = r.senderValue.map { format($0, unit: r.unit) } ?? format(r.value, unit: r.unit)
            let left = max(w(sv, f), w((r.senderName ?? "Target").uppercased(), lab, tab: false))
            let right = max(w(value, f), w("YOU", lab, tab: false))
            size = CGSize(width: left + 22 + right, height: TextRun.capHeight(f) + 10 + labCap)
        case .bold:
            let f = FontBook.named("BebasNeue-Regular", size: 132)
            size = CGSize(width: max(w(value, f) - 3, labW), height: TextRun.capHeight(f) + 14 + labCap)
        case .bar:
            let f = FontBook.named("InterTight-Medium", size: 46)
            size = CGSize(width: max(240, w(value, f) + 10 + labW), height: TextRun.capHeight(f) + 16 + 7)
        case .tally:
            let f = FontBook.named("JetBrainsMono-Light", size: 40)
            let total = r.unit == .reps ? max(1, min(40, Int(r.value.rounded()))) : 20
            let cols = min(total, 20), rows = (total + 19) / 20
            let ticks = CGFloat(cols) * 7.5 - 4.5
            size = CGSize(width: max(w(value, f) - 1 + 8 + labW, ticks),
                          height: TextRun.capHeight(f) + 14 + CGFloat(rows) * 16 + CGFloat(rows - 1) * 6)
        }
        if let t = tag(look, r) {
            let tw = w(t, lab, tab: false)
            size.width = max(size.width, look.style == .ring ? max(96, tw) : tw)
            size.height += 10 + labCap
        }
        // A little room for descenders.
        size.height += 3
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }
}

// MARK: - Rendering

/// Draws the graphic with Core Graphics in a top-left (y-down) context.
/// Runs for the SwiftUI preview and for every exported frame.
struct LookRenderer {
    let canvasSize: CGSize

    /// Points per reference point: designs use a 360-wide canvas.
    var unit: CGFloat { canvasSize.width / 360 }

    func frame(_ look: RepLook, _ r: RepResult) -> CGRect {
        let s = LookEvaluator.referenceSize(look, r)
        let k = unit * CGFloat(look.scale)
        return CGRect(x: CGFloat(look.x) * canvasSize.width, y: CGFloat(look.y) * canvasSize.height,
                      width: s.width * k, height: s.height * k)
    }

    func draw(_ look: RepLook, _ r: RepResult, at t: Double, in ctx: CGContext) {
        let k = unit * CGFloat(look.scale)
        let origin = frame(look, r).origin
        let color = CGColor(srgbRed: look.color.r, green: look.color.g, blue: look.color.b, alpha: look.color.a)
        let value = LookEvaluator.format(LookEvaluator.value(r, at: t), unit: r.unit)
        let tag = LookEvaluator.tag(look, r)

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        let glow = look.isDark ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        switch look.backdrop {
        case .none:
            break
        case .shadow:
            ctx.setShadow(offset: CGSize(width: 0, height: 1 * k), blur: 10 * k, color: glow.copy(alpha: look.isDark ? 0.75 : 0.7))
        case .panel:
            // A soft card behind the graphic, sized to it.
            let size = frame(look, r).size
            let pad = 12 * k
            let card = CGPath(roundedRect: CGRect(x: -pad, y: -pad, width: size.width + 2 * pad, height: size.height + 2 * pad),
                              cornerWidth: 14 * k, cornerHeight: 14 * k, transform: nil)
            ctx.addPath(card)
            ctx.setFillColor(glow.copy(alpha: look.isDark ? 0.78 : 0.5) ?? glow)
            ctx.fillPath()
        }

        var bottom: CGFloat = 0
        switch look.style {
        case .quiet:
            let numFont = FontBook.named("JetBrainsMono-Light", size: 64 * k)
            let num = TextRun(value, font: numFont, color: color)
            let numTop: CGFloat = 0
            num.draw(at: CGPoint(x: -2 * k, y: numTop + TextRun.capHeight(numFont)), in: ctx)
            let lineY = TextRun.capHeight(numFont) + 12 * k
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: 0, y: lineY, width: 34 * k, height: 1.5 * k))
            let labFont = FontBook.named("JetBrainsMono-Regular", size: 11 * k)
            let lab = TextRun(r.graphicLabel, font: labFont, color: color, tabularNumbers: false)
            let labBase = lineY + 8 * k + TextRun.capHeight(labFont)
            lab.draw(at: CGPoint(x: 0, y: labBase), in: ctx)
            bottom = labBase
        case .ring:
            let d = 96 * k, lw = 2 * k
            let rect = CGRect(x: lw, y: lw, width: d - 2 * lw, height: d - 2 * lw)
            ctx.setLineWidth(lw)
            ctx.setStrokeColor(color.copy(alpha: 0.25) ?? color)
            ctx.strokeEllipse(in: rect)
            let p = LookEvaluator.progress(r, at: t)
            if p > 0 {
                let c = CGPoint(x: d / 2, y: d / 2)
                let start = -CGFloat.pi / 2
                ctx.setLineWidth(2.5 * k)
                ctx.setLineCap(.round)
                ctx.setStrokeColor(color)
                ctx.addArc(center: c, radius: rect.width / 2, startAngle: start, endAngle: start + 2 * .pi * CGFloat(p), clockwise: false)
                ctx.strokePath()
            }
            let numFont = FontBook.named("JetBrainsMono-Light", size: 26 * k)
            let num = TextRun(value, font: numFont, color: color)
            num.draw(at: CGPoint(x: (d - num.width) / 2, y: d / 2 + TextRun.capHeight(numFont) / 2 - 4 * k), in: ctx)
            let labFont = FontBook.named("JetBrainsMono-Regular", size: 9 * k)
            let lab = TextRun(r.graphicLabel, font: labFont, color: color, tabularNumbers: false)
            lab.draw(at: CGPoint(x: (d - lab.width) / 2, y: d / 2 + 22 * k), in: ctx)
            bottom = d
        case .bold, .bar, .tally:
            break   // drawn by drawExtra below
        case .challenge:
            let numFont = FontBook.named("JetBrainsMono-Light", size: 48 * k)
            let labFont = FontBook.named("JetBrainsMono-Regular", size: 11 * k)
            let cap = TextRun.capHeight(numFont)
            let senderValue = r.senderValue.map { LookEvaluator.format($0, unit: r.unit) } ?? LookEvaluator.format(r.value, unit: r.unit)
            let senderName = (r.senderName ?? "Target").uppercased()
            let faded = color.copy(alpha: 0.55) ?? color
            let left = TextRun(senderValue, font: numFont, color: faded)
            left.draw(at: CGPoint(x: -2 * k, y: cap), in: ctx)
            let leftLab = TextRun(senderName, font: labFont, color: faded, tabularNumbers: false)
            let labBase = cap + 10 * k + TextRun.capHeight(labFont)
            leftLab.draw(at: CGPoint(x: 0, y: labBase), in: ctx)
            let x2 = max(left.width, leftLab.width) + 22 * k
            let right = TextRun(value, font: numFont, color: color)
            right.draw(at: CGPoint(x: x2 - 2 * k, y: cap), in: ctx)
            TextRun("YOU", font: labFont, color: color, tabularNumbers: false).draw(at: CGPoint(x: x2, y: labBase), in: ctx)
            bottom = labBase
        }

        if look.style == .bold || look.style == .bar || look.style == .tally {
            bottom = drawExtra(look.style, r, value: value, at: t, color: color, k: k, in: ctx)
        }

        if let tag {
            let font = FontBook.named("JetBrainsMono-Regular", size: 11 * k)
            let run = TextRun(tag, font: font, color: color.copy(alpha: 0.85) ?? color, tabularNumbers: false)
            let x: CGFloat = look.style == .ring ? (96 * k - run.width) / 2 : 0
            run.draw(at: CGPoint(x: x, y: bottom + 10 * k + TextRun.capHeight(font)), in: ctx)
        }

        ctx.restoreGState()
    }

    /// Bold, Bar and Tally. Returns the bottom edge, for the label under it.
    private func drawExtra(_ style: LookStyle, _ r: RepResult, value: String, at t: Double, color: CGColor, k: CGFloat, in ctx: CGContext) -> CGFloat {
        let dim = color.copy(alpha: 0.25) ?? color
        let labFont = FontBook.named("JetBrainsMono-Regular", size: 11 * k)
        switch style {
        case .bold:
            // Poster numerals: tall condensed figures, label underneath.
            let numFont = FontBook.named("BebasNeue-Regular", size: 132 * k)
            let cap = TextRun.capHeight(numFont)
            TextRun(value, font: numFont, color: color).draw(at: CGPoint(x: -3 * k, y: cap), in: ctx)
            let labBase = cap + 14 * k + TextRun.capHeight(labFont)
            TextRun(r.graphicLabel, font: labFont, color: color, tabularNumbers: false).draw(at: CGPoint(x: 0, y: labBase), in: ctx)
            return labBase
        case .bar:
            // Broadcast lower third: number, unit, and a progress line.
            let width = 240 * k
            let numFont = FontBook.named("InterTight-Medium", size: 46 * k)
            let cap = TextRun.capHeight(numFont)
            let num = TextRun(value, font: numFont, color: color)
            num.draw(at: CGPoint(x: -2 * k, y: cap), in: ctx)
            TextRun(r.graphicLabel, font: labFont, color: color, tabularNumbers: false)
                .draw(at: CGPoint(x: num.width + 10 * k, y: cap), in: ctx)
            let barY = cap + 16 * k
            ctx.setFillColor(dim)
            ctx.fill(CGRect(x: 0, y: barY, width: width, height: 3 * k))
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: 0, y: barY, width: width * CGFloat(LookEvaluator.progress(r, at: t)), height: 3 * k))
            return barY + 3 * k + 4 * k
        default:
            // Tally: one tick per rep (or segments of the time left).
            let numFont = FontBook.named("JetBrainsMono-Light", size: 40 * k)
            let cap = TextRun.capHeight(numFont)
            let num = TextRun(value, font: numFont, color: color)
            num.draw(at: CGPoint(x: -1 * k, y: cap), in: ctx)
            TextRun(r.graphicLabel, font: labFont, color: color, tabularNumbers: false)
                .draw(at: CGPoint(x: num.width + 8 * k, y: cap), in: ctx)
            let total = r.unit == .reps ? max(1, min(40, Int(r.value.rounded()))) : 20
            let done = r.unit == .reps
                ? min(total, Int((Double(value) ?? 0).rounded()))
                : Int((LookEvaluator.progress(r, at: t) * Double(total)).rounded())
            let perRow = 20, tickW = 3 * k, gap = 4.5 * k, tickH = 16 * k
            var y = cap + 14 * k
            for i in 0..<total {
                let col = i % perRow
                if i > 0 && col == 0 { y += tickH + 6 * k }
                ctx.setFillColor(i < done ? color : dim)
                ctx.fill(CGRect(x: CGFloat(col) * (tickW + gap), y: y, width: tickW, height: tickH))
            }
            return y + tickH
        }
    }

    /// Small REP wordmark, bottom right, on free exports.
    func drawWatermark(in ctx: CGContext) {
        let w = 64 * unit
        let h = w * 6 / 16
        let path = Wordmark.cgPath(in: CGRect(x: canvasSize.width - w - 18 * unit, y: canvasSize.height - h - 22 * unit, width: w, height: h))
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.75))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

extension FontBook {
    /// Any bundled font by PostScript name.
    /// Cached: creating a CTFont every frame is slow.
    static func named(_ name: String, size: CGFloat) -> CTFont {
        let key = "\(name)-\(Int(size * 10))"
        namedLock.lock(); defer { namedLock.unlock() }
        if let hit = namedCache[key] { return hit }
        let font = CTFontCreateWithName(name as CFString, size, nil)
        namedCache[key] = font
        return font
    }
    private static let namedLock = NSLock()
    nonisolated(unsafe) private static var namedCache: [String: CTFont] = [:]
}

// MARK: - Wordmark

/// The REP wordmark (from the supplied Rep-2.svg, viewBox 16×6).
enum Wordmark {
    static let viewBox = CGSize(width: 16, height: 6)
    static let paths = [
        "M4.49077 2.1C4.49077 2.61714 4.32862 3.05429 4.00434 3.41143C3.68295 3.76857 3.24574 4.00857 2.69272 4.13143L4.62106 6H3.03148L1.25081 4.18286V6H0V0H2.09337C2.82302 0 3.40499 0.2 3.8393 0.6C4.27361 0.997143 4.49077 1.49714 4.49077 2.1ZM1.25081 1.02857V3.22286H1.89359C2.32501 3.22286 2.65363 3.13143 2.87948 2.94857C3.10821 2.76286 3.22258 2.48857 3.22258 2.12571C3.22258 1.77429 3.11835 1.50429 2.90988 1.31571C2.70141 1.12429 2.42055 1.02857 2.06732 1.02857H1.25081Z",
        "M6.09453 6V0H9.8296V1.04571H7.34535V2.65714H9.43003V3.70286H7.34535V4.95429H9.90777V6H6.09453Z",
        "M13.5592 4.44H12.8122V6H11.5614V0H13.5592C13.9298 0 14.27 0.057143 14.5798 0.171429C14.8896 0.285714 15.1473 0.442857 15.3529 0.642857C15.5585 0.84 15.7177 1.07429 15.8306 1.34571C15.9435 1.61714 16 1.90857 16 2.22C16 2.53143 15.9435 2.82286 15.8306 3.09429C15.7177 3.36571 15.5585 3.60143 15.3529 3.80143C15.1473 3.99857 14.8896 4.15429 14.5798 4.26857C14.27 4.38286 13.9298 4.44 13.5592 4.44ZM14.3974 3.09857C14.6203 2.89 14.7318 2.59714 14.7318 2.22C14.7318 1.84286 14.6203 1.55 14.3974 1.34143C14.1773 1.13286 13.8632 1.02857 13.4549 1.02857H12.8122V3.41143H13.4549C13.8632 3.41143 14.1773 3.30714 14.3974 3.09857Z",
    ]

    /// The wordmark scaled into `rect`.
    static func cgPath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        let sx = rect.width / viewBox.width, sy = rect.height / viewBox.height
        let t = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: sx, y: sy)
        for d in paths {
            if let p = SVGPathParser.parse(d) { path.addPath(p, transform: t) }
        }
        return path
    }
}

/// Minimal SVG path-data parser: M L H V C Z (absolute and relative).
enum SVGPathParser {
    static func parse(_ d: String) -> CGPath? {
        var tokens: [String] = []
        var current = ""
        func flush() { if !current.isEmpty { tokens.append(current); current = "" } }
        for ch in d {
            if ch.isLetter && ch != "e" && ch != "E" {
                flush(); tokens.append(String(ch))
            } else if ch == "," || ch == " " || ch == "\n" {
                flush()
            } else if ch == "-" {
                if let last = current.last, last == "e" || last == "E" { current.append(ch) } else { flush(); current.append(ch) }
            } else if ch == "." {
                if current.contains(".") { flush() }
                current.append(ch)
            } else {
                current.append(ch)
            }
        }
        flush()

        let path = CGMutablePath()
        var i = 0
        var cmd: Character = "M"
        var p = CGPoint.zero
        var start = CGPoint.zero
        func num() -> CGFloat? {
            guard i < tokens.count, let v = Double(tokens[i]) else { return nil }
            i += 1
            return CGFloat(v)
        }
        while i < tokens.count {
            if let c = tokens[i].first, tokens[i].count == 1, c.isLetter {
                cmd = c
                i += 1
                if c == "Z" || c == "z" { path.closeSubpath(); p = start; continue }
            }
            let rel = cmd.isLowercase
            switch cmd.uppercased().first! {
            case "M":
                guard let x = num(), let y = num() else { return path }
                p = rel ? CGPoint(x: p.x + x, y: p.y + y) : CGPoint(x: x, y: y)
                path.move(to: p); start = p
                cmd = rel ? "l" : "L"
            case "L":
                guard let x = num(), let y = num() else { return path }
                p = rel ? CGPoint(x: p.x + x, y: p.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: p)
            case "H":
                guard let x = num() else { return path }
                p = CGPoint(x: rel ? p.x + x : x, y: p.y)
                path.addLine(to: p)
            case "V":
                guard let y = num() else { return path }
                p = CGPoint(x: p.x, y: rel ? p.y + y : y)
                path.addLine(to: p)
            case "C":
                guard let x1 = num(), let y1 = num(), let x2 = num(), let y2 = num(), let x = num(), let y = num() else { return path }
                let o = rel ? p : .zero
                let c1 = CGPoint(x: o.x + x1, y: o.y + y1), c2 = CGPoint(x: o.x + x2, y: o.y + y2)
                p = CGPoint(x: o.x + x, y: o.y + y)
                path.addCurve(to: p, control1: c1, control2: c2)
            default:
                i += 1
            }
        }
        return path
    }
}

extension RepResult {
    /// Timed efforts run on a real clock, so the number and the start–end
    /// window must agree or the counter jumps at the end. Keeps the start,
    /// makes the number whole seconds and puts the end exactly that far after.
    mutating func fitTimed(duration: Double) {
        guard unit == .sec else { return }
        let d = duration > 0 ? duration : .infinity
        let s = max(0, min(activeStart ?? 0, d == .infinity ? .infinity : max(0, d - 1)))
        var v = max(1, value.rounded())
        if s + v > d { v = max(1, (d - s).rounded(.down)) }
        activeStart = s
        activeEnd = min(d, s + v)
        value = v
    }

    /// Sets the window from dragged ends; the number follows it.
    mutating func setTimedWindow(start: Double, end: Double, duration: Double) {
        activeStart = max(0, start)
        value = max(1, (end - max(0, start)).rounded())
        fitTimed(duration: duration)
    }
}
