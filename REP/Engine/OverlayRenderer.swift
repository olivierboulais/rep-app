import Foundation
import CoreGraphics
import CoreText

/// Everything needed to draw the graphics for one frame. A plain value type,
/// so the export compositor can hold a copy on its own queue.
struct OverlayScene {
    var layers: [WidgetLayer]
    var collection: GraphicsCollection
    var accent: RGBAColor
    var duration: Double
    var watermark: Bool
    /// v5 single graphic. When set, it replaces the widget layers.
    var look: RepLook? = nil
    var result: RepResult? = nil

    init(project: Project, watermark: Bool = false) {
        look = project.look
        result = project.result
        layers = project.sortedLayers
        collection = project.collection
        accent = project.accent
        duration = project.media?.duration ?? 0
        self.watermark = watermark
    }

    init(layers: [WidgetLayer], collection: GraphicsCollection, accent: RGBAColor, duration: Double, watermark: Bool = false) {
        self.layers = layers.sorted { $0.zIndex < $1.zIndex }
        self.collection = collection
        self.accent = accent
        self.duration = duration
        self.watermark = watermark
    }
}

/// Draws widget layers with Core Graphics. The same code runs for the editor
/// preview (SwiftUI Canvas) and for every exported frame (OverlayCompositor),
/// so what you see is what you export (PRD §22, §26).
///
/// The context must be top-left oriented (y grows downward) and sized to `canvasSize`.
struct OverlayRenderer {
    let canvasSize: CGSize

    private var unit: CGFloat { CanvasGeometry.unit(for: canvasSize) }

    // MARK: Public

    func draw(_ scene: OverlayScene, at time: Double, in ctx: CGContext) {
        if let look = scene.look, let result = scene.result {
            let renderer = LookRenderer(canvasSize: canvasSize)
            renderer.draw(look, result, at: time, in: ctx)
            if scene.watermark { renderer.drawWatermark(in: ctx) }
            return
        }
        for layer in scene.layers where WidgetEvaluator.isVisible(layer, at: time) {
            let drawing = makeDrawing(for: layer, scene: scene, at: time)
            let center = CanvasGeometry.toPoints(layer.transform.center, in: canvasSize)
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: CGFloat(layer.transform.rotation))
            ctx.translateBy(x: -drawing.size.width / 2, y: -drawing.size.height / 2)
            ctx.setAlpha(CGFloat(layer.opacity))
            // A soft shadow keeps graphics legible on bright footage.
            // Bound the offscreen layer to the graphic plus its shadow, not the whole frame.
            let pad = 40 * unit
            ctx.clip(to: CGRect(x: -pad, y: -pad, width: drawing.size.width + 2 * pad, height: drawing.size.height + 2 * pad))
            ctx.setShadow(offset: .zero, blur: 14 * unit,
                          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            drawing.draw(ctx)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        if scene.watermark { drawWatermark(in: ctx) }
    }

    /// Unrotated bounds of a layer in canvas points, centred on its position.
    func bounds(of layer: WidgetLayer, scene: OverlayScene, at time: Double) -> CGRect {
        let size = makeDrawing(for: layer, scene: scene, at: time).size
        let c = CanvasGeometry.toPoints(layer.transform.center, in: canvasSize)
        return CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
    }

    /// Topmost visible, unlocked layer under `point`.
    func hitTest(_ point: CGPoint, scene: OverlayScene, at time: Double) -> WidgetLayer? {
        for layer in scene.layers.reversed() where WidgetEvaluator.isVisible(layer, at: time) && !layer.isLocked {
            let rect = bounds(of: layer, scene: scene, at: time).insetBy(dx: -12, dy: -12)
            // Undo the rotation around the layer centre before testing.
            let c = CGPoint(x: rect.midX, y: rect.midY)
            let r = CGFloat(-layer.transform.rotation)
            let dx = point.x - c.x, dy = point.y - c.y
            let local = CGPoint(x: c.x + dx * cos(r) - dy * sin(r), y: c.y + dx * sin(r) + dy * cos(r))
            if rect.contains(local) { return layer }
        }
        return nil
    }

    // MARK: Layout

    private struct Drawing {
        let size: CGSize
        let draw: (CGContext) -> Void
    }

    private func makeDrawing(for layer: WidgetLayer, scene: OverlayScene, at time: Double) -> Drawing {
        let display = WidgetEvaluator.display(for: layer, at: time, mediaDuration: scene.duration)
        let k = unit * CGFloat(layer.transform.scale)
        let accent = (layer.color ?? scene.accent).cgColor
        let collection = layer.collection ?? scene.collection

        switch layer.kind {
        case .progressBar:
            return progressBar(display, k: k, accent: accent)
        case .text:
            return text(display.primary, collection: collection, k: k, accent: accent)
        case .challengeCard:
            return challengeCard(display, layer: layer, k: k, accent: accent)
        case .repCounter, .countdown, .stopwatch, .weight:
            switch collection {
            case .editorial: return editorial(display, k: k, accent: accent)
            case .broadcast: return broadcast(display, k: k, accent: accent)
            case .performance: return performance(display, k: k, accent: accent)
            case .minimal: return minimal(display, k: k, accent: accent)
            case .challenge: return challengeCard(display, layer: layer, k: k, accent: accent)
            }
        }
    }

    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    private static let ink = RGBAColor.ink.cgColor

    // Editorial: big Bebas number, bottom-aligned column with target and label.
    private func editorial(_ d: WidgetDisplay, k: CGFloat, accent: CGColor) -> Drawing {
        let n = 300 * k
        let numFont = FontBook.font(.bebas, size: n)
        let number = TextRun(d.primary, font: numFont, color: accent)
        let capN = TextRun.capHeight(numFont)
        let secFont = FontBook.font(.bebas, size: 0.22 * n)
        let labFont = FontBook.font(.bebas, size: 0.16 * n)
        let secondary = d.secondary.map { TextRun($0, font: secFont, color: Self.white) }
        let label = TextRun(d.label.uppercased(), font: labFont, color: Self.white)
        let gap = 0.06 * n
        let columnWidth = max(secondary?.width ?? 0, label.width)
        let size = CGSize(width: number.width + (columnWidth > 0 ? gap + columnWidth : 0), height: capN)
        return Drawing(size: size) { ctx in
            number.draw(at: CGPoint(x: 0, y: capN), in: ctx)
            let x = number.width + gap
            let labelBaseline = capN - 0.03 * n
            label.draw(at: CGPoint(x: x, y: labelBaseline), in: ctx)
            if let secondary {
                let y = labelBaseline - TextRun.capHeight(labFont) - 0.02 * n - 0.01 * n
                secondary.draw(at: CGPoint(x: x, y: y), in: ctx)
            }
        }
    }

    // Broadcast: solid plates, condensed italic.
    private func broadcast(_ d: WidgetDisplay, k: CGFloat, accent: CGColor) -> Drawing {
        let f = 64 * k
        let font = FontBook.font(.barlowExtraBoldItalic, size: f)
        let cap = TextRun.capHeight(font)
        let padX = 0.36 * f, padY = 0.26 * f
        var plates: [(TextRun, CGColor)] = []
        if !d.label.isEmpty { plates.append((TextRun(d.label.uppercased(), font: font, color: Self.ink), Self.white)) }
        plates.append((TextRun(d.primary, font: font, color: Self.ink), accent))
        if let s = d.secondary { plates.append((TextRun(s, font: font, color: Self.white), RGBAColor(hex: 0x26272B).cgColor)) }
        let height = cap + 2 * padY
        let width = plates.reduce(0) { $0 + $1.0.width + 2 * padX }
        return Drawing(size: CGSize(width: width, height: height)) { ctx in
            ctx.saveGState()
            let clip = CGPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerWidth: 0.1 * f, cornerHeight: 0.1 * f, transform: nil)
            ctx.addPath(clip); ctx.clip()
            var x: CGFloat = 0
            for (run, fill) in plates {
                let w = run.width + 2 * padX
                ctx.setFillColor(fill)
                ctx.fill(CGRect(x: x, y: 0, width: w, height: height))
                run.draw(at: CGPoint(x: x + padX, y: padY + cap), in: ctx)
                x += w
            }
            ctx.restoreGState()
        }
    }

    // Performance: 270° ring on a soft disc, number in the middle.
    private func performance(_ d: WidgetDisplay, k: CGFloat, accent: CGColor) -> Drawing {
        let dia = 360 * k
        let stroke = 0.07 * dia
        let numFont = FontBook.font(.spaceGroteskBold, size: 0.28 * dia)
        let labFont = FontBook.font(.spaceGroteskBold, size: 0.075 * dia)
        let number = TextRun(d.primary, font: numFont, color: Self.white)
        let label = TextRun(d.label.uppercased(), font: labFont, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.75))
        let progress = CGFloat(d.progress ?? 1)
        return Drawing(size: CGSize(width: dia, height: dia)) { ctx in
            let c = CGPoint(x: dia / 2, y: dia / 2)
            ctx.setFillColor(RGBAColor(hex: 0x0E0F11, alpha: 0.72).cgColor)
            ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: dia, height: dia))
            let r = dia / 2 - stroke
            let start = CGFloat.pi * 0.75, sweep = CGFloat.pi * 1.5
            ctx.setLineWidth(stroke); ctx.setLineCap(.round)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18))
            ctx.addArc(center: c, radius: r, startAngle: start, endAngle: start + sweep, clockwise: false); ctx.strokePath()
            if progress > 0.001 {
                ctx.setStrokeColor(accent)
                ctx.addArc(center: c, radius: r, startAngle: start, endAngle: start + sweep * progress, clockwise: false); ctx.strokePath()
            }
            let capN = TextRun.capHeight(numFont)
            number.draw(at: CGPoint(x: c.x - number.width / 2, y: c.y + capN / 2 - 0.04 * dia), in: ctx)
            label.draw(at: CGPoint(x: c.x - label.width / 2, y: c.y + capN / 2 + 0.1 * dia), in: ctx)
        }
    }

    // Minimal: light number, hairline, small label. No plate.
    private func minimal(_ d: WidgetDisplay, k: CGFloat, accent: CGColor) -> Drawing {
        let numFont = FontBook.font(.manropeLight, size: 200 * k)
        let labFont = FontBook.font(.manropeMedium, size: 40 * k)
        let number = TextRun(d.primary, font: numFont, color: Self.white)
        let labelText = [d.label.capitalized, d.secondary].compactMap { $0 }.joined(separator: " · ")
        let label = TextRun(labelText, font: labFont, color: Self.white)
        let capN = TextRun.capHeight(numFont), capL = TextRun.capHeight(labFont)
        let gap = 26 * k, line = 3 * k
        let width = max(number.width, label.width, 260 * k)
        let height = capN + gap + line + gap + capL
        return Drawing(size: CGSize(width: width, height: height)) { ctx in
            number.draw(at: CGPoint(x: 0, y: capN), in: ctx)
            ctx.setFillColor(accent)
            ctx.fill(CGRect(x: 0, y: capN + gap, width: 260 * k, height: line))
            label.draw(at: CGPoint(x: 0, y: height), in: ctx)
        }
    }

    // Challenge: solid accent card with result and the call to reply.
    private func challengeCard(_ d: WidgetDisplay, layer: WidgetLayer, k: CGFloat, accent: CGColor) -> Drawing {
        let w = 880 * k, pad = 54 * k
        let headFont = FontBook.font(.archivoSemiBold, size: 38 * k)
        let numFont = FontBook.font(.archivoExtraBold, size: 210 * k)
        let labFont = FontBook.font(.archivoSemiBold, size: 48 * k)
        let callFont = FontBook.font(.archivoExtraBold, size: 78 * k)
        let head = TextRun("CHALLENGE COMPLETE", font: headFont, color: Self.ink)
        let number = TextRun(d.primary, font: numFont, color: Self.ink)
        let label = TextRun(d.label.uppercased(), font: labFont, color: Self.ink)
        let call = TextRun(layer.data.headline, font: callFont, color: Self.ink)
        let capH = TextRun.capHeight(headFont), capN = TextRun.capHeight(numFont), capC = TextRun.capHeight(callFont)
        let g1 = 40 * k, g2 = 44 * k, rule = 5 * k
        let height = pad + capH + g1 + capN + g2 + rule + g2 + capC + pad
        return Drawing(size: CGSize(width: w, height: height)) { ctx in
            let card = CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: height), cornerWidth: 60 * k, cornerHeight: 60 * k, transform: nil)
            ctx.addPath(card); ctx.setFillColor(accent); ctx.fillPath()
            var y = pad + capH
            head.draw(at: CGPoint(x: pad, y: y), in: ctx)
            y += g1 + capN
            number.draw(at: CGPoint(x: pad, y: y), in: ctx)
            label.draw(at: CGPoint(x: pad + number.width + 26 * k, y: y), in: ctx)
            y += g2
            ctx.setFillColor(Self.ink); ctx.fill(CGRect(x: pad, y: y, width: w - 2 * pad, height: rule))
            y += rule + g2 + capC
            call.draw(at: CGPoint(x: pad, y: y), in: ctx)
            // Arrow ↗
            let a = 56 * k, ax = w - pad - a, ay = y - capC
            ctx.setStrokeColor(Self.ink); ctx.setLineWidth(9 * k); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: ax, y: ay + a)); ctx.addLine(to: CGPoint(x: ax + a, y: ay))
            ctx.move(to: CGPoint(x: ax + a * 0.3, y: ay)); ctx.addLine(to: CGPoint(x: ax + a, y: ay)); ctx.addLine(to: CGPoint(x: ax + a, y: ay + a * 0.7))
            ctx.strokePath()
        }
    }

    private func text(_ string: String, collection: GraphicsCollection, k: CGFloat, accent: CGColor) -> Drawing {
        let value = string.isEmpty ? " " : string
        switch collection {
        case .broadcast:
            return broadcast(WidgetDisplay(primary: value.uppercased(), secondary: nil, label: "", progress: nil), k: k, accent: accent)
        default:
            let font: CTFont
            switch collection {
            case .editorial: font = FontBook.font(.bebas, size: 120 * k)
            case .performance: font = FontBook.font(.spaceGroteskBold, size: 84 * k)
            case .minimal: font = FontBook.font(.manropeLight, size: 90 * k)
            default: font = FontBook.font(.archivoExtraBold, size: 84 * k)
            }
            let run = TextRun(collection == .editorial ? value.uppercased() : value, font: font, color: Self.white, tabularNumbers: false)
            let cap = TextRun.capHeight(font)
            return Drawing(size: CGSize(width: run.width, height: cap)) { ctx in
                run.draw(at: CGPoint(x: 0, y: cap), in: ctx)
            }
        }
    }

    private func progressBar(_ d: WidgetDisplay, k: CGFloat, accent: CGColor) -> Drawing {
        let w = 880 * k, h = 18 * k
        let p = CGFloat(d.progress ?? 0)
        return Drawing(size: CGSize(width: w, height: h)) { ctx in
            let track = CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)
            ctx.addPath(track); ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.25)); ctx.fillPath()
            if p > 0 {
                let fill = CGPath(roundedRect: CGRect(x: 0, y: 0, width: max(h, w * p), height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)
                ctx.addPath(fill); ctx.setFillColor(accent); ctx.fillPath()
            }
        }
    }

    private func drawWatermark(in ctx: CGContext) {
        let font = FontBook.font(.bebas, size: 54 * unit)
        let run = TextRun("REP", font: font, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.7))
        let cap = TextRun.capHeight(font)
        run.draw(at: CGPoint(x: canvasSize.width - run.width - 48 * unit, y: canvasSize.height - 300 * unit + cap), in: ctx)
    }
}
