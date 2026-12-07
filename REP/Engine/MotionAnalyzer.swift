import AVFoundation
import CoreGraphics
import Vision
import Accelerate

/// What detection found in a clip. Only ever shown as a suggestion: the
/// person confirms or edits it before it reaches the graphic.
struct MotionSuggestion: Equatable {
    var unit: LookUnit
    var value: Double
    var repTimes: [Double] = []
    var activeStart: Double? = nil
    var activeEnd: Double? = nil
}

/// On-device rep counting and effort timing with Apple's body-pose
/// detection. No network, no external AI service (PRD §4).
///
/// Reps: several body signals are measured (heights and joint angles, scaled
/// to the person's torso so distance from the camera doesn't matter). The one
/// that repeats most clearly in this clip is used, with a small preference
/// for the signals that usually fit the named exercise.
enum MotionAnalyzer {
    enum Kind {
        case reps
        case dynamicHold        // keeps moving: battle ropes, sled push
        case hold(Shape)        // holds a position still
    }

    /// What a held position looks like, to tell it from standing still.
    enum Shape {
        case hang        // wrists above the head
        case horizontal  // plank, side plank, hollow hold
        case inverted    // handstand: feet above the head
        case bent        // wall sit, deep squat: knees bent
        case any
    }

    /// Body signals a rep can show up in.
    enum Signal: CaseIterable {
        case shoulderHeight, hipHeight, headHeight, wristHeight, wristToShoulder
        case elbowAngle, kneeAngle, hipAngle
        // Side to side and toward/away: rowing, lunges, sled, anything filmed head-on.
        case shoulderSide, hipSide, wristSide, bodySize

        var isAngle: Bool { self == .elbowAngle || self == .kneeAngle || self == .hipAngle }
    }

    static func kind(for exercise: String, unit: LookUnit) -> Kind {
        let e = exercise.lowercased()
        if unit == .reps { return .reps }
        return holdShape(for: e).map { .hold($0) } ?? .dynamicHold
    }

    /// Exercises that are held still, and what the position looks like.
    static func holdShape(for exercise: String) -> Shape? {
        let e = exercise.lowercased()
        if e.contains("hang") { return .hang }
        if e.contains("plank") || e.contains("hollow") || e.contains("superman") || e.contains("bridge") { return .horizontal }
        if e.contains("handstand") || e.contains("headstand") { return .inverted }
        if e.contains("wall sit") || e.contains("squat hold") || e.contains("deep squat") || e.contains("horse") { return .bent }
        if e.contains("hold") || e.contains("l-sit") || e.contains("static") || e.contains("isometric") { return .any }
        if let item = ChallengeItem.forExercise(exercise), item.category == .mobility { return .any }
        return nil
    }

    /// Signals that usually carry the movement for an exercise.
    static func preferred(for exercise: String) -> Set<Signal> {
        let e = exercise.lowercased()
        if e.contains("pull") || e.contains("chin") || e.contains("muscle") { return [.headHeight, .shoulderHeight, .elbowAngle, .wristToShoulder] }
        if e.contains("push") || e.contains("dip") || e.contains("bench") { return [.shoulderHeight, .headHeight, .elbowAngle] }
        if e.contains("squat") || e.contains("lunge") || e.contains("jump") || e.contains("thruster") { return [.hipHeight, .kneeAngle, .headHeight] }
        if e.contains("swing") || e.contains("deadlift") || e.contains("clean") || e.contains("row") { return [.wristHeight, .hipAngle, .wristToShoulder] }
        if e.contains("press") || e.contains("curl") || e.contains("raise") { return [.wristToShoulder, .elbowAngle, .wristHeight] }
        if e.contains("sit") || e.contains("crunch") { return [.headHeight, .hipAngle, .shoulderHeight] }
        if e.contains("row") || e.contains("rower") || e.contains("erg") || e.contains("roamer") { return [.bodySize, .shoulderSide, .elbowAngle, .kneeAngle] }
        return []
    }

    // MARK: Entry point

    /// Analyses a clip. Returns nil when it can't tell with reasonable confidence.
    static func analyze(url: URL, exercise: String, unit: LookUnit) async -> MotionSuggestion? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0.5 else { return nil }
        // ~15 samples a second, at most 900 frames.
        let step = max(1.0 / 15.0, duration / 900)
        let times = stride(from: 0.0, to: duration, by: step).map { $0 }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let tol = CMTime(seconds: step / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tol
        generator.requestedTimeToleranceAfter = tol

        let kind = kind(for: exercise, unit: unit)
        var poses = [Pose?](repeating: nil, count: times.count)
        var thumbs = [[Float]?](repeating: nil, count: times.count)
        var actualTimes = times
        let cmTimes = times.map { CMTime(seconds: $0, preferredTimescale: 600) }
        for await result in generator.images(for: cmTimes) {
            if Task.isCancelled { return nil }
            let i = Int((result.requestedTime.seconds / step).rounded())
            if i >= 0, i < actualTimes.count, let actual = try? result.actualTime, actual.isNumeric { actualTimes[i] = actual.seconds }
            if i >= 0, i < poses.count, let image = try? result.image {
                poses[i] = detectPose(in: image)
                thumbs[i] = grey(image)
            }
        }

        if case .reps = kind {
            var signals: [[Double?]] = []
            var heights: [Int] = []
            if poses.compactMap({ $0 }).count >= max(5, poses.count / 4) {
                let torsos = poses.compactMap { $0?.torso }.sorted()
                // No torso (hips hidden): fall back to shoulder width as the body's ruler.
                let widths = poses.compactMap { p -> Double? in
                    guard let p, let l = p[.leftShoulder], let r = p[.rightShoulder] else { return nil }
                    let d = Double(hypot(l.x - r.x, l.y - r.y)); return d > 0.02 ? d * 1.6 : nil
                }.sorted()
                if let ruler = torsos.isEmpty ? (widths.isEmpty ? nil : widths[widths.count / 2]) : torsos[torsos.count / 2] {
                    for s in Signal.allCases {
                        if s == .headHeight || s == .shoulderHeight || s == .hipHeight { heights.append(signals.count) }
                        signals.append(poses.map { $0.flatMap { signalValue($0, s, torso: ruler) } })
                    }
                    // Head first, then shoulders, then hips.
                    heights.sort { a, b in
                        let order: [Signal] = [.headHeight, .shoulderHeight, .hipHeight]
                        return order.firstIndex(of: Signal.allCases[a])! < order.firstIndex(of: Signal.allCases[b])!
                    }
                }
            }
            signals += pixelComponents(thumbs: thumbs).map { $0.map { Optional($0) } }
            guard var reps = Rhythm.count(signals: signals, heights: heights, times: times), !reps.isEmpty else { return nil }
            // Map to the frames' real times (decoded frames can sit a little off the request).
            reps = reps.map { r in
                let f = r / step, i = max(0, min(actualTimes.count - 2, Int(f)))
                return actualTimes[i] + (f - Double(i)) * (actualTimes[i + 1] - actualTimes[i])
            }
            return MotionSuggestion(unit: .reps, value: Double(reps.count), repTimes: reps)
        }
        if case .dynamicHold = kind, poses.compactMap({ $0 }).count < max(5, poses.count / 3) { return nil }

        switch kind {
        case .reps:
            return nil
        case .dynamicHold:
            let energy = motionEnergy(poses)
            guard let w = activeWindow(energy.map { $0 > energyThreshold(energy) }, times: times, step: step) else { return nil }
            return MotionSuggestion(unit: .sec, value: (w.1 - w.0).rounded(), activeStart: w.0, activeEnd: w.1)
        case .hold(let shape):
            guard let w = holdWindow(poses: poses, thumbs: thumbs, times: times, step: step, shape: shape) else { return nil }
            return MotionSuggestion(unit: .sec, value: (w.1 - w.0).rounded(.down), activeStart: w.0, activeEnd: w.1)
        }
    }

    // MARK: Pose

    struct Pose {
        /// Points with x scaled by the image aspect, so distances and angles are true.
        var points: [VNHumanBodyPoseObservation.JointName: CGPoint]
        subscript(_ j: VNHumanBodyPoseObservation.JointName) -> CGPoint? { points[j] }
        func mid(_ a: VNHumanBodyPoseObservation.JointName, _ b: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            switch (points[a], points[b]) {
            case let (p?, q?): return CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
            case let (p?, nil): return p
            case let (nil, q?): return q
            default: return nil
            }
        }
        /// Neck to mid-hip, the body's own ruler.
        var torso: Double? {
            guard let n = points[.neck] ?? mid(.leftShoulder, .rightShoulder), let h = mid(.leftHip, .rightHip) else { return nil }
            let d = Double(hypot(n.x - h.x, n.y - h.y))
            return d > 0.02 ? d : nil
        }
    }

    static func detectPose(in image: CGImage) -> Pose? {
        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.max(by: { area($0) < area($1) }),
              let all = try? obs.recognizedPoints(.all) else { return nil }
        let aspect = CGFloat(image.width) / CGFloat(max(1, image.height))
        var pts: [VNHumanBodyPoseObservation.JointName: CGPoint] = [:]
        for (name, p) in all where p.confidence > 0.25 { pts[name] = CGPoint(x: p.location.x * aspect, y: p.location.y) }
        return pts.count >= 5 ? Pose(points: pts) : nil
    }

    /// Picks the biggest person in frame (the one training, not the crowd).
    private static func area(_ o: VNHumanBodyPoseObservation) -> CGFloat {
        guard let pts = try? o.recognizedPoints(.all).values.filter({ $0.confidence > 0.25 }), pts.count > 2 else { return 0 }
        let xs = pts.map(\.location.x), ys = pts.map(\.location.y)
        return (xs.max()! - xs.min()!) * (ys.max()! - ys.min()!)
    }

    static func angle(_ a: CGPoint?, _ b: CGPoint?, _ c: CGPoint?) -> Double? {
        guard let a, let b, let c else { return nil }
        let v1 = CGVector(dx: a.x - b.x, dy: a.y - b.y), v2 = CGVector(dx: c.x - b.x, dy: c.y - b.y)
        let n = hypot(v1.dx, v1.dy) * hypot(v2.dx, v2.dy)
        guard n > 0 else { return nil }
        return Double(acos(max(-1, min(1, (v1.dx * v2.dx + v1.dy * v2.dy) / n))))
    }

    /// Mean of the left and right angle, or whichever side is visible.
    static func sideAngle(_ p: Pose, _ l: (VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName),
                          _ r: (VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName)) -> Double? {
        let a = angle(p[l.0], p[l.1], p[l.2]), b = angle(p[r.0], p[r.1], p[r.2])
        switch (a, b) {
        case let (x?, y?): return (x + y) / 2
        default: return a ?? b
        }
    }

    /// Vision coordinates: origin bottom-left, y up. Heights are divided by
    /// the torso so a near or far camera gives the same numbers.
    static func signalValue(_ p: Pose, _ s: Signal, torso: Double) -> Double? {
        func h(_ pt: CGPoint?) -> Double? { pt.map { Double($0.y) / torso } }
        switch s {
        case .shoulderHeight: return h(p.mid(.leftShoulder, .rightShoulder))
        case .hipHeight: return h(p.mid(.leftHip, .rightHip))
        case .headHeight: return h(p[.nose] ?? p[.neck])
        case .wristHeight: return h(p.mid(.leftWrist, .rightWrist))
        case .wristToShoulder:
            guard let w = p.mid(.leftWrist, .rightWrist), let s = p.mid(.leftShoulder, .rightShoulder) else { return nil }
            return Double(w.y - s.y) / torso
        case .elbowAngle: return sideAngle(p, (.leftShoulder, .leftElbow, .leftWrist), (.rightShoulder, .rightElbow, .rightWrist))
        case .kneeAngle: return sideAngle(p, (.leftHip, .leftKnee, .leftAnkle), (.rightHip, .rightKnee, .rightAnkle))
        case .hipAngle: return sideAngle(p, (.leftShoulder, .leftHip, .leftKnee), (.rightShoulder, .rightHip, .rightKnee))
        case .shoulderSide: return p.mid(.leftShoulder, .rightShoulder).map { Double($0.x) / torso }
        case .hipSide: return p.mid(.leftHip, .rightHip).map { Double($0.x) / torso }
        case .wristSide: return p.mid(.leftWrist, .rightWrist).map { Double($0.x) / torso }
        case .bodySize:
            // Apparent size grows as the person comes toward the camera.
            if let t = p.torso { return t / torso }
            guard let l = p[.leftShoulder], let r = p[.rightShoulder] else { return nil }
            return Double(hypot(l.x - r.x, l.y - r.y)) * 1.6 / torso
        }
    }

    // MARK: Choosing the signal

    struct Candidate {
        let signal: Signal
        let reps: [Double]
        let score: Double
    }

    static func bestReps(poses: [Pose?], times: [Double], prefer: Set<Signal>) -> [Double]? {
        guard let c = bestRepsCandidate(poses: poses, times: times, prefer: prefer), c.score > 0.15 else { return nil }
        return c.reps
    }

    /// Tries every signal and keeps the clearest, most regular one.
    static func bestRepsCandidate(poses: [Pose?], times: [Double], prefer: Set<Signal>) -> (reps: [Double], score: Double)? {
        let torsos = poses.compactMap { $0?.torso }.sorted()
        guard !torsos.isEmpty else { return nil }
        let torso = torsos[torsos.count / 2]
        let dt = times.count > 1 ? times[1] - times[0] : 0.1

        var candidates: [Candidate] = []
        for s in Signal.allCases {
            let raw = poses.map { $0.flatMap { signalValue($0, s, torso: torso) } }
            guard raw.compactMap({ $0 }).count >= raw.count / 2 else { continue }
            let minAmp = s.isAngle ? 0.30 : 0.08   // ~17°, or 8% of the torso
            let reps = countReps(raw, times: times, minAmplitude: minAmp)
            guard !reps.isEmpty else { continue }
            let filled = fillGaps(raw) ?? []
            var score = periodicity(movingAverage(filled, window: max(3, Int(0.25 / dt))), dt: dt)
            score *= regularity(reps)
            if prefer.contains(s) { score *= 1.25 }
            candidates.append(Candidate(signal: s, reps: reps, score: score))
        }
        guard let best = candidates.max(by: { $0.score < $1.score }) else { return nil }
        return (best.reps, best.score)
    }

    // MARK: Whole-picture motion

    /// 36×64 greyscale copy of a frame, for whole-picture motion.
    static func grey(_ image: CGImage) -> [Float]? {
        let w = 36, h = 64
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? bytes.map { Float($0) / 255 } : nil
    }

    /// Finds the main repeating change in the picture (its first principal
    /// components over time). Works when no body is detected: odd angles,
    /// people close to the floor, partial framing.
    static func pixelComponents(thumbs: [[Float]?]) -> [[Double]] {
        guard let d = thumbs.compactMap({ $0 }).first?.count, d > 0 else { return [] }
        let n = thumbs.count
        guard n > 20, thumbs.compactMap({ $0 }).count > n * 2 / 3 else { return [] }
        // Fill missing frames with the previous one, then centre each pixel.
        var rows: [[Float]] = []
        var last = thumbs.compactMap { $0 }.first!
        for t in thumbs { if let t { last = t }; rows.append(last) }
        var mean = [Float](repeating: 0, count: d)
        for r in rows { vDSP_vadd(mean, 1, r, 1, &mean, 1, vDSP_Length(d)) }
        var inv = 1 / Float(n)
        vDSP_vsmul(mean, 1, &inv, &mean, 1, vDSP_Length(d))
        var x = [Float](); x.reserveCapacity(n * d)
        for r in rows { var c = [Float](repeating: 0, count: d); vDSP_vsub(mean, 1, r, 1, &c, 1, vDSP_Length(d)); x += c }

        // Gram matrix G = X Xᵀ (n×n), then its top eigenvectors by power iteration.
        var g = [Float](repeating: 0, count: n * n)
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(n), Int32(n), Int32(d), 1, x, Int32(d), x, Int32(d), 0, &g, Int32(n))
        var found: [[Float]] = []
        var gen = SystemRandomNumberGenerator()
        for _ in 0..<2 {
            var v = (0..<n).map { _ in Float.random(in: -1...1, using: &gen) }
            for _ in 0..<80 {
                var w = [Float](repeating: 0, count: n)
                cblas_sgemv(CblasRowMajor, CblasNoTrans, Int32(n), Int32(n), 1, g, Int32(n), v, 1, 0, &w, 1)
                for f in found { var dot: Float = 0; vDSP_dotpr(w, 1, f, 1, &dot, vDSP_Length(n)); var m = -dot; vDSP_vsma(f, 1, &m, w, 1, &w, 1, vDSP_Length(n)) }
                var norm: Float = 0; vDSP_svesq(w, 1, &norm, vDSP_Length(n)); norm = sqrt(norm)
                guard norm > 0 else { break }
                var sc = 1 / norm; vDSP_vsmul(w, 1, &sc, &v, 1, vDSP_Length(n))
            }
            found.append(v)
        }
        return found.map { $0.map(Double.init) }
    }

    /// Kept for tests: counts reps from the whole picture alone.
    static func pixelRepsCandidate(thumbs: [[Float]?], times: [Double]) -> (reps: [Double], score: Double)? {
        let comps = pixelComponents(thumbs: thumbs)
        guard !comps.isEmpty, let reps = Rhythm.count(signals: comps.map { $0.map { Optional($0) } }, times: times) else { return nil }
        return (reps, 1)
    }

    /// Peak autocorrelation for rep-like periods (0.6–6 s). 1 is a perfect repeat.
    static func periodicity(_ v: [Double], dt: Double) -> Double {
        Rhythm.period(v, dt: dt).map { max(0, min(1, $0.1)) } ?? 0
    }

    /// 1 when reps take the same time, lower when they're erratic.
    static func regularity(_ reps: [Double]) -> Double {
        guard reps.count >= 3 else { return 0.8 }
        let gaps = zip(reps.dropFirst(), reps).map { $0 - $1 }
        let m = gaps.reduce(0, +) / Double(gaps.count)
        guard m > 0 else { return 0 }
        let sd = sqrt(gaps.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(gaps.count))
        return max(0.2, 1 - sd / m)
    }

    // MARK: Holds

    /// Does this pose look like the held position?
    static func matches(_ p: Pose, _ shape: Shape) -> Bool {
        switch shape {
        case .any: return true
        case .hang:
            guard let head = p[.nose] ?? p[.neck], let w = p.mid(.leftWrist, .rightWrist) else { return false }
            return w.y > head.y
        case .horizontal:
            guard let s = p.mid(.leftShoulder, .rightShoulder),
                  let a = p.mid(.leftAnkle, .rightAnkle) ?? p.mid(.leftKnee, .rightKnee) ?? p.mid(.leftHip, .rightHip) else { return false }
            return abs(s.y - a.y) < 0.6 * abs(s.x - a.x)
        case .inverted:
            guard let head = p[.nose] ?? p[.neck], let a = p.mid(.leftAnkle, .rightAnkle) ?? p.mid(.leftKnee, .rightKnee) else { return false }
            return a.y > head.y
        case .bent:
            guard let k = sideAngle(p, (.leftHip, .leftKnee, .leftAnkle), (.rightHip, .rightKnee, .rightAnkle)) else { return false }
            return k < 2.4   // knees bent past ~140°
        }
    }

    /// The held stretch: the longest still period in the right position,
    /// so getting into position and breaking the hold aren't timed.
    static func holdWindow(poses: [Pose?], thumbs: [[Float]?], times: [Double], step: Double, shape: Shape) -> (Double, Double)? {
        let seen = poses.compactMap { $0 }.count
        let usePose = seen >= max(5, poses.count / 3)
        // How much is moving at each moment: the body when it's visible, else the picture.
        var energy = usePose ? motionEnergy(poses) : pictureEnergy(thumbs)
        energy = movingAverage(energy, window: max(3, Int((0.5 / step).rounded()) | 1))
        guard let still = stillThreshold(energy) else { return nil }

        // Still moments, with short wobbles (under 0.7 s) joined in.
        var flags = energy.map { $0 <= still }
        let gap = Int((0.7 / step).rounded())
        var lastTrue = -1
        for i in flags.indices where flags[i] {
            if lastTrue >= 0, i - lastTrue > 1, i - lastTrue <= gap { for j in (lastTrue + 1)..<i { flags[j] = true } }
            lastTrue = i
        }

        // Candidate stretches of at least 2 s, scored by length and position match.
        var best: (Int, Int, Double)? = nil
        var i = 0
        while i < flags.count {
            guard flags[i] else { i += 1; continue }
            var j = i
            while j + 1 < flags.count && flags[j + 1] { j += 1 }
            let length = times[j] - times[i]
            if length >= 2 {
                var fit = 1.0
                if usePose && shape != .any {
                    let span = poses[i...j].compactMap { $0 }
                    fit = span.isEmpty ? 0.5 : Double(span.filter { matches($0, shape) }.count) / Double(span.count)
                }
                let score = length * (fit >= 0.5 ? fit : 0.05)
                if score > (best?.2 ?? 0) { best = (i, j, score) }
            }
            i = j + 1
        }
        guard let b = best else { return nil }
        return (times[b.0], min(times[b.1] + step, times[times.count - 1] + step))
    }

    /// Frame-to-frame change of the whole picture.
    static func pictureEnergy(_ thumbs: [[Float]?]) -> [Double] {
        var out = [Double](repeating: 0, count: thumbs.count)
        for i in 1..<max(1, thumbs.count) {
            guard let a = thumbs[i - 1], let b = thumbs[i], a.count == b.count else { continue }
            var d: Float = 0
            for k in a.indices { d += abs(a[k] - b[k]) }
            out[i] = Double(d) / Double(a.count)
        }
        if out.count > 1 { out[0] = out[1] }
        return out
    }

    /// Splits still from moving (Otsu's method on log motion).
    static func stillThreshold(_ energy: [Double]) -> Double? {
        let logs = energy.map { log($0 + 1e-4) }
        guard let lo = logs.min(), let hi = logs.max(), hi - lo > 0.5 else { return nil }
        let bins = 64
        var hist = [Double](repeating: 0, count: bins)
        for v in logs { hist[min(bins - 1, Int((v - lo) / (hi - lo) * Double(bins)))] += 1 }
        let total = Double(logs.count)
        var sumAll = 0.0
        for (k, h) in hist.enumerated() { sumAll += Double(k) * h }
        var wB = 0.0, sumB = 0.0, bestVar = -1.0, bestK = 0
        for k in 0..<bins {
            wB += hist[k]; if wB == 0 { continue }
            let wF = total - wB; if wF == 0 { break }
            sumB += Double(k) * hist[k]
            let mB = sumB / wB, mF = (sumAll - sumB) / wF
            let between = wB * wF * (mB - mF) * (mB - mF)
            if between > bestVar { bestVar = between; bestK = k }
        }
        return exp(lo + (Double(bestK) + 0.5) / Double(bins) * (hi - lo)) - 1e-4
    }

    // MARK: Signal processing

    /// Linear interpolation across missing samples. Nil if there's nothing to fill from.
    static func fillGaps(_ raw: [Double?]) -> [Double]? {
        let known = raw.enumerated().compactMap { i, v in v.map { (i, $0) } }
        guard let first = known.first, let last = known.last else { return nil }
        var out = [Double](repeating: 0, count: raw.count)
        for i in 0..<first.0 { out[i] = first.1 }
        for i in last.0..<raw.count { out[i] = last.1 }
        for (a, b) in zip(known, known.dropFirst()) {
            out[a.0] = a.1
            let span = b.0 - a.0
            if span > 1 { for k in 1..<span { out[a.0 + k] = a.1 + (b.1 - a.1) * Double(k) / Double(span) } }
        }
        out[last.0] = last.1
        return out
    }

    /// Counts full cycles with hysteresis. A rep is leaving the starting
    /// position and coming back; returns the time each rep finished.
    static func countReps(_ raw: [Double?], times: [Double], minAmplitude: Double = 0.03) -> [Double] {
        guard raw.count == times.count, raw.count > 8, let filled = fillGaps(raw) else { return [] }
        let dt = times[1] - times[0]
        let smooth = movingAverage(filled, window: max(3, Int((0.2 / dt).rounded()) | 1))
        let sorted = smooth.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.05)], hi = sorted[Int(Double(sorted.count - 1) * 0.95)]
        let amp = hi - lo
        guard amp > minAmplitude else { return [] }
        let low = lo + amp * 0.3, high = lo + amp * 0.7

        // Starting side: where the body sits in the first half second.
        let head = smooth.prefix(max(3, Int(0.5 / dt)))
        let startHigh = head.reduce(0, +) / Double(head.count) >= lo + amp / 2

        var reps: [Double] = []
        var away = false
        var leftAt = 0.0
        for (i, x) in smooth.enumerated() {
            let atStart = startHigh ? x > high : x < low
            let atFar = startHigh ? x < low : x > high
            if atFar && !away { away = true; leftAt = times[i] }
            else if atStart && away {
                away = false
                // Too quick to be a rep: a twitch, not a movement.
                if times[i] - leftAt >= 0.25, reps.last.map({ times[i] - $0 >= 0.4 }) ?? true { reps.append(times[i]) }
            }
        }
        return reps
    }

    static func movingAverage(_ v: [Double], window: Int) -> [Double] {
        guard v.count > window, window > 1 else { return v }
        let h = window / 2
        var prefix = [0.0]
        prefix.reserveCapacity(v.count + 1)
        for x in v { prefix.append(prefix.last! + x) }
        return v.indices.map { i in
            let a = max(0, i - h), b = min(v.count - 1, i + h)
            return (prefix[b + 1] - prefix[a]) / Double(b - a + 1)
        }
    }

    /// Removes single-frame flickers in yes/no detections.
    static func smoothFlags(_ f: [Bool]) -> [Bool] {
        let v = movingAverage(f.map { $0 ? 1 : 0 }, window: 5)
        return v.map { $0 >= 0.5 }
    }

    /// Mean keypoint displacement between samples, relative to the torso.
    static func motionEnergy(_ poses: [Pose?]) -> [Double] {
        let torsos = poses.compactMap { $0?.torso }.sorted()
        let torso = torsos.isEmpty ? 1 : torsos[torsos.count / 2]
        var out = [Double](repeating: 0, count: poses.count)
        for i in 1..<max(1, poses.count) {
            guard let a = poses[i - 1], let b = poses[i] else { continue }
            var sum = 0.0, n = 0.0
            for (j, p) in b.points { if let q = a.points[j] { sum += Double(hypot(p.x - q.x, p.y - q.y)); n += 1 } }
            out[i] = n > 0 ? sum / n / torso : 0
        }
        return movingAverage(out, window: 7)
    }

    static func energyThreshold(_ e: [Double]) -> Double {
        let s = e.sorted()
        guard !s.isEmpty else { return 1 }
        return max(0.01, s[Int(Double(s.count - 1) * 0.9)] * 0.35)
    }

    /// Longest run of true flags, joining gaps under a second. Needs ≥ 2 s.
    static func activeWindow(_ flags: [Bool], times: [Double], step: Double) -> (Double, Double)? {
        var best: (Int, Int)? = nil
        var startIdx: Int? = nil
        var lastTrue = -1
        let maxGap = Int((1.0 / step).rounded())
        for (i, f) in flags.enumerated() {
            if f {
                if startIdx == nil || i - lastTrue > maxGap {
                    if let s = startIdx, lastTrue >= 0, best.map({ lastTrue - s > $0.1 - $0.0 }) ?? true { best = (s, lastTrue) }
                    startIdx = i
                }
                lastTrue = i
            }
        }
        if let s = startIdx, lastTrue >= 0, best.map({ lastTrue - s > $0.1 - $0.0 }) ?? true { best = (s, lastTrue) }
        guard let b = best, times[b.1] - times[b.0] >= 2 else { return nil }
        return (times[b.0], min(times[b.1] + step, times.last! + step))
    }
}
