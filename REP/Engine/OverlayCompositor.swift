import AVFoundation
import CoreImage
import CoreGraphics
import ImageIO
import Metal

/// Carries the scene for one export into the compositor.
final class OverlayInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid

    let sourceTrackID: CMPersistentTrackID
    let sourceTransform: CGAffineTransform
    let scene: OverlayScene
    /// Where the exported part starts in the original clip, so graphics stay on clip time.
    let timeOffset: Double

    init(timeRange: CMTimeRange, sourceTrackID: CMPersistentTrackID, sourceTransform: CGAffineTransform, scene: OverlayScene, timeOffset: Double = 0) {
        self.timeRange = timeRange
        self.timeOffset = timeOffset
        self.sourceTrackID = sourceTrackID
        self.sourceTransform = sourceTransform
        self.scene = scene
        self.requiredSourceTrackIDs = [NSNumber(value: sourceTrackID)]
    }
}

/// Renders every exported frame: the source video (oriented and aspect-filled
/// to the canvas) with the widget graphics drawn on top by `OverlayRenderer`.
/// Frames are rendered from the composition timestamp, never from a clock.
final class OverlayCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {

    let sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]

    // GPU-backed when available; the CPU path is far too slow for 1080p frames.
    private let ciContext: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        }
        return CIContext(options: [.cacheIntermediates: false])
    }()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    // Drain autoreleased frame objects after every frame, or memory climbs
    // until iOS closes the app on long or 4K clips.
    private let queue = DispatchQueue(label: "rep.compositor", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private var cancelled = false
    // The v5 graphic only changes when its number or ring does, so it's drawn
    // once per change and reused for every frame in between.
    private var overlayKey = ""
    private var overlayImage: CIImage?

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func cancelAllPendingVideoCompositionRequests() {
        queue.sync { cancelled = true }
        queue.async { self.cancelled = false }
    }

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async {
            if self.cancelled {
                request.finishCancelledRequest()
                return
            }
            autoreleasepool {
                do {
                    let frame = try self.render(request)
                    request.finish(withComposedVideoFrame: frame)
                } catch {
                    request.finish(with: error)
                }
            }
        }
    }

    enum CompositorError: Error { case badInstruction, noSourceFrame, noOutputBuffer, noContext }

    private func render(_ request: AVAsynchronousVideoCompositionRequest) throws -> CVPixelBuffer {
        guard let instruction = request.videoCompositionInstruction as? OverlayInstruction else { throw CompositorError.badInstruction }
        guard let source = request.sourceFrame(byTrackID: instruction.sourceTrackID) else { throw CompositorError.noSourceFrame }
        guard let output = request.renderContext.newPixelBuffer() else { throw CompositorError.noOutputBuffer }

        let size = request.renderContext.size
        let canvas = CGRect(origin: .zero, size: size)

        // 1. Video: orient, aspect-fill, centre.
        var image = CIImage(cvPixelBuffer: source).oriented(Self.orientation(for: instruction.sourceTransform))
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let scale = max(size.width / image.extent.width, size.height / image.extent.height)
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        image = image.transformed(by: CGAffineTransform(translationX: (size.width - image.extent.width) / 2,
                                                         y: (size.height - image.extent.height) / 2))
        let background = CIImage(color: .black).cropped(to: canvas)
        var frame = image.composited(over: background).cropped(to: canvas)

        // v5 graphic: cached image composited on the GPU in the same pass.
        if let look = instruction.scene.look, let result = instruction.scene.result {
            let t = request.compositionTime.seconds + instruction.timeOffset
            let key = "\(size.width)x\(size.height)|\(LookEvaluator.value(result, at: t))|\(LookEvaluator.progress(result, at: t))"
            if key != overlayKey || overlayImage == nil {
                overlayImage = drawLook(look, result, at: t, watermark: instruction.scene.watermark, size: size)
                overlayKey = key
            }
            if let overlay = overlayImage { frame = overlay.composited(over: frame) }
            ciContext.render(frame, to: output, bounds: canvas, colorSpace: colorSpace)
            return output
        }

        ciContext.render(frame, to: output, bounds: canvas, colorSpace: colorSpace)

        // 2. Widget layers (older projects) drawn straight into the output buffer.
        CVPixelBufferLockBaseAddress(output, [])
        defer { CVPixelBufferUnlockBaseAddress(output, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(output),
                                  width: CVPixelBufferGetWidth(output),
                                  height: CVPixelBufferGetHeight(output),
                                  bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(output),
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw CompositorError.noContext }
        // Flip to the top-left space the renderer uses.
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: 1, y: -1)
        let renderer = OverlayRenderer(canvasSize: CGSize(width: ctx.width, height: ctx.height))
        renderer.draw(instruction.scene, at: request.compositionTime.seconds + instruction.timeOffset, in: ctx)
        return output
    }

    /// Draws the graphic (and watermark) on a transparent canvas.
    private func drawLook(_ look: RepLook, _ result: RepResult, at t: Double, watermark: Bool, size: CGSize) -> CIImage? {
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        let renderer = LookRenderer(canvasSize: size)
        renderer.draw(look, result, at: t, in: ctx)
        if watermark { renderer.drawWatermark(in: ctx) }
        return ctx.makeImage().map { CIImage(cgImage: $0) }
    }

    /// Maps a track's preferredTransform to an image orientation.
    static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (t.a, t.b, t.c, t.d) {
        case (0, 1, -1, 0): return .right
        case (0, -1, 1, 0): return .left
        case (-1, 0, 0, -1): return .down
        default: return .up
        }
    }
}
