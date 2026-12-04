import AVFoundation
import CoreGraphics
import Vision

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
enum MotionAnalyzer {
    /// Which signal to watch for each exercise.
    enum Kind {
        case reps(Signal)
        case dynamicHold   // keeps moving: battle ropes, sled push
        case hang          // still, wrists above the head
        case plank         // still, body horizontal
    }

    enum Signal { case shoulders, neckToWrists, wristsToHips, hips }

    static func kind(for exercise: String, unit: LookUnit) -> Kind {
        let e = exercise.lowercased()
        if unit == .reps {
            if e.contains("pull") { return .reps(.neckToWrists) }
            if e.contains("swing") { return .reps(.wristsToHips) }
            if e.contains("squat") { return .reps(.hips) }
            return .reps(.shoulders)
        }
        if e.contains("hang") { return .hang }
        if e.contains("plank") { return .plank }
        return .dynamicHold
    }

    /// Analyses a clip. Returns nil when it can't tell with reasonable confidence.
    static func analyze(url: URL, exercise: String, unit: LookUnit) async -> MotionSuggestion? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0.5 else { return nil }
        let step = max(0.1, duration / 600)
        let times = stride(from: 0.0, to: duration, by: step).map { $0 }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        let tol = CMTime(seconds: step / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tol
        generator.requestedTimeToleranceAfter = tol

        var poses: [Pose?] = []
        poses.reserveCapacity(times.count)
        for t in times {
            if Task.isCancelled { return nil }
            guard let image = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image else {
                poses.append(nil); continue
            }
            poses.append(detectPose(in: image))
        }
        guard poses.compactMap({ $0 }).count >= max(5, poses.count / 4) else { return nil }

        switch kind(for: exercise, unit: unit) {
        case .reps(let signal):
            let values = poses.map { $0.flatMap { signalValue($0, signal) } }
            let reps = countReps(values, times: times)
            guard reps.count > 0 else { return nil }
            return MotionSuggestion(unit: .reps, value: Double(reps.count), repTimes: reps)
        case .dynamicHold:
            let energy = motionEnergy(poses)
            guard let w = activeWindow(energy.map { $0 > energyThreshold(energy) }, times: times, step: step) else { return nil }
            return MotionSuggestion(unit: .sec, value: (w.1 - w.0).rounded(), activeStart: w.0, activeEnd: w.1)
        case .hang:
            let flags = poses.map { p -> Bool in
                guard let p, let nose = p[.nose] ?? p[.neck], let lw = p[.leftWrist], let rw = p[.rightWrist] else { return false }
                return lw.y > nose.y && rw.y > nose.y
            }
            guard let w = activeWindow(flags, times: times, step: step) else { return nil }
            return MotionSuggestion(unit: .sec, value: (w.1 - w.0).rounded(), activeStart: w.0, activeEnd: w.1)
        case .plank:
            let flags = poses.map { p -> Bool in
                guard let p, let s = p.mid(.leftShoulder, .rightShoulder), let a = p.mid(.leftAnkle, .rightAnkle) else { return false }
                return abs(s.y - a.y) < 0.18 && abs(s.x - a.x) > 0.25
            }
            guard let w = activeWindow(flags, times: times, step: step) else { return nil }
            return MotionSuggestion(unit: .sec, value: (w.1 - w.0).rounded(), activeStart: w.0, activeEnd: w.1)
        }
    }

    // MARK: Pose

    struct Pose {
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
    }

    static func detectPose(in image: CGImage) -> Pose? {
        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.max(by: { $0.confidence < $1.confidence }),
              let all = try? obs.recognizedPoints(.all) else { return nil }
        var pts: [VNHumanBodyPoseObservation.JointName: CGPoint] = [:]
        for (name, p) in all where p.confidence > 0.3 { pts[name] = p.location }
        return pts.count >= 4 ? Pose(points: pts) : nil
    }

    /// Vision coordinates: origin bottom-left, y up.
    static func signalValue(_ p: Pose, _ s: Signal) -> Double? {
        switch s {
        case .shoulders: return p.mid(.leftShoulder, .rightShoulder).map { Double($0.y) }
        case .hips: return p.mid(.leftHip, .rightHip).map { Double($0.y) }
        case .neckToWrists:
            guard let n = p[.neck] ?? p[.nose], let w = p.mid(.leftWrist, .rightWrist) else { return nil }
            return Double(n.y - w.y)
        case .wristsToHips:
            guard let w = p.mid(.leftWrist, .rightWrist), let h = p.mid(.leftHip, .rightHip) else { return nil }
            return Double(w.y - h.y)
        }
    }

    // MARK: Signal processing

    /// Fills gaps, smooths, then counts full cycles with hysteresis.
    /// Returns the time each rep finished.
    static func countReps(_ raw: [Double?], times: [Double]) -> [Double] {
        var v = raw
        // Fill gaps by carrying the last value forward/backward.
        var last: Double? = nil
        for i in v.indices { if let x = v[i] { last = x } else { v[i] = last } }
        last = nil
        for i in v.indices.reversed() { if let x = v[i] { last = x } else { v[i] = last } }
        let filled = v.compactMap { $0 }
        guard filled.count == raw.count, filled.count > 8 else { return [] }
        let smooth = movingAverage(filled, window: 5)
        let sorted = smooth.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.1)], hi = sorted[Int(Double(sorted.count - 1) * 0.9)]
        let amp = hi - lo
        guard amp > 0.03 else { return [] }
        let low = lo + amp * 0.35, high = lo + amp * 0.65
        var reps: [Double] = []
        var state = smooth[0] > high ? 1 : (smooth[0] < low ? -1 : 0)
        var wentLow = state == -1
        for (i, x) in smooth.enumerated() {
            if x < low { if state != -1 { state = -1; wentLow = true } }
            else if x > high {
                if state == -1 && wentLow {
                    // Back at the top: one full rep.
                    if reps.last.map({ times[i] - $0 > 0.35 }) ?? true { reps.append(times[i]) }
                    wentLow = false
                }
                state = 1
            }
        }
        return reps
    }

    static func movingAverage(_ v: [Double], window: Int) -> [Double] {
        guard v.count > window else { return v }
        let h = window / 2
        return v.indices.map { i in
            let a = max(0, i - h), b = min(v.count - 1, i + h)
            return v[a...b].reduce(0, +) / Double(b - a + 1)
        }
    }

    /// Mean keypoint displacement between samples.
    static func motionEnergy(_ poses: [Pose?]) -> [Double] {
        var out = [Double](repeating: 0, count: poses.count)
        for i in 1..<max(1, poses.count) {
            guard let a = poses[i - 1], let b = poses[i] else { continue }
            var sum = 0.0, n = 0.0
            for (j, p) in b.points { if let q = a.points[j] { sum += Double(hypot(p.x - q.x, p.y - q.y)); n += 1 } }
            out[i] = n > 0 ? sum / n : 0
        }
        return movingAverage(out, window: 5)
    }

    static func energyThreshold(_ e: [Double]) -> Double {
        let s = e.sorted()
        guard !s.isEmpty else { return 1 }
        return max(0.004, s[Int(Double(s.count - 1) * 0.9)] * 0.35)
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
