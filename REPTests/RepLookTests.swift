import XCTest
@testable import REP

final class RepLookTests: XCTestCase {

    func testCountdownStartsWhenTheEffortStarts() {
        let r = RepResult(exercise: "Battle ropes", value: 30, unit: .sec, activeStart: 2, activeEnd: 32)
        XCTAssertEqual(LookEvaluator.value(r, at: 0), 30)
        XCTAssertEqual(LookEvaluator.value(r, at: 2), 30)
        XCTAssertEqual(LookEvaluator.value(r, at: 2.5), 30)
        XCTAssertEqual(LookEvaluator.value(r, at: 12), 20)
        XCTAssertEqual(LookEvaluator.value(r, at: 40), 0)
    }

    func testScrubbingBackwardMatchesPlayingForward() {
        let r = RepResult(exercise: "Push-ups", value: 3, unit: .reps, repTimes: [1, 2, 3])
        let forward = LookEvaluator.value(r, at: 2.5)
        _ = LookEvaluator.value(r, at: 3.5)
        XCTAssertEqual(LookEvaluator.value(r, at: 2.5), forward)
        XCTAssertEqual(forward, 2)
    }

    func testRepsWithoutMarksShowTheTypedTotal() {
        let r = RepResult(exercise: "Push-ups", value: 18, unit: .reps)
        XCTAssertEqual(LookEvaluator.value(r, at: 0), 18)
    }

    func testWeightIsStatic() {
        let r = RepResult(exercise: "Squat", value: 102.5, unit: .kg)
        XCTAssertEqual(LookEvaluator.format(LookEvaluator.value(r, at: 5), unit: .kg), "102.5")
        XCTAssertEqual(LookEvaluator.format(225, unit: .lb), "225")
    }

    func testLabelModes() {
        var look = RepLook()
        let r = RepResult(exercise: "Dead hang", value: 60, unit: .sec)
        XCTAssertEqual(LookEvaluator.tag(look, r), "DEAD HANG")
        look.labelMode = .custom
        look.customLabel = "  "
        XCTAssertNil(LookEvaluator.tag(look, r))
        look.customLabel = "Day 12"
        XCTAssertEqual(LookEvaluator.tag(look, r), "DAY 12")
        look.labelMode = .none
        XCTAssertNil(LookEvaluator.tag(look, r))
    }

    func testFramesUseNormalizedCoordinates() {
        let look = RepLook(x: 0.5, y: 0.25, scale: 1)
        let r = RepResult(exercise: "", value: 1, unit: .reps)
        let small = LookRenderer(canvasSize: CGSize(width: 360, height: 640)).frame(look, r)
        let big = LookRenderer(canvasSize: CGSize(width: 1080, height: 1920)).frame(look, r)
        XCTAssertEqual(small.minX * 3, big.minX, accuracy: 0.001)
        XCTAssertEqual(small.minY * 3, big.minY, accuracy: 0.001)
        XCTAssertEqual(small.width * 3, big.width, accuracy: 0.001)
    }

    func testWordmarkPathFillsItsBox() {
        let path = Wordmark.cgPath(in: CGRect(x: 0, y: 0, width: 160, height: 60))
        let box = path.boundingBox
        XCTAssertGreaterThan(box.width, 100)
        XCTAssertLessThanOrEqual(box.maxX, 160.5)
    }

    func testRepCountingOnASyntheticSignal() {
        let times = (0..<110).map { Double($0) * 0.1 }
        let raw: [Double?] = times.map { cos(.pi * $0) }   // a 2-second cycle
        XCTAssertEqual(MotionAnalyzer.countReps(raw, times: times).count, 5)
    }

    func testFlatSignalCountsNothing() {
        let times = (0..<100).map { Double($0) * 0.1 }
        XCTAssertTrue(MotionAnalyzer.countReps(times.map { _ in 0.5 }, times: times).isEmpty)
    }

    func testActiveWindowSkipsTheSetUp() {
        let times = (0..<100).map { Double($0) * 0.1 }
        let flags = times.map { $0 >= 2 && $0 < 8 }
        let w = MotionAnalyzer.activeWindow(flags, times: times, step: 0.1)
        XCTAssertNotNil(w)
        XCTAssertEqual(w!.0, 2, accuracy: 0.11)
        XCTAssertEqual(w!.1, 8, accuracy: 0.11)
    }

    func testWholePictureCountsAMovingShape() {
        // A bright band moving up and down on a 2-second cycle, 15 frames a second.
        let times = (0..<165).map { Double($0) / 15 }
        let thumbs: [[Float]?] = times.map { t in
            let centre = 32 + 20 * cos(Double.pi * t)
            return (0..<(36 * 64)).map { i in abs(Double(i / 36) - centre) < 5 ? 1 : 0 }
        }
        let c = MotionAnalyzer.pixelRepsCandidate(thumbs: thumbs, times: times)
        XCTAssertEqual(c?.reps.count, 5)
    }

    func testAdjustedTotalKeepsCountingUp() {
        var r = RepResult(exercise: "Push-ups", value: 20, unit: .reps, repTimes: [1, 2, 3])
        XCTAssertEqual(LookEvaluator.value(r, at: 0.5), 0)
        XCTAssertEqual(LookEvaluator.value(r, at: 2.5), 2)
        XCTAssertEqual(LookEvaluator.value(r, at: 3.5), 20)   // extra reps land at the last mark
        r.value = 2
        XCTAssertEqual(LookEvaluator.value(r, at: 3.5), 2)    // fewer reps stop early
    }

    /// A set-up pause, six reps with one shallow, slow drift and noise.
    func testRhythmCountsShallowRepAndIgnoresSetUp() {
        let times = stride(from: 0.0, to: 14.0, by: 1.0 / 15).map { $0 }
        var gen = SeededGenerator(seed: 3)
        let x: [Double?] = times.map { t in
            var v = t < 2 ? 1 : cos(2 * .pi * (t - 2) / 1.5)
            if t >= 6.5 && t < 8 { v = 1 - 0.45 * (1 - v) }    // a shallow rep
            if t >= 11 { v = 1 }                               // holding at the end
            return v + 0.02 * t + Double.random(in: -0.05...0.05, using: &gen)
        }
        XCTAssertEqual(Rhythm.count(signals: [x], times: times)?.count, 6)
    }

    /// Fast reps that slow right down as the person tires: 12 at 1.2 s, then 4 at 3.6 s.
    /// One tempo for the whole clip used to merge the fast ones (8 counted).
    func testRhythmFollowsATempoThatSlowsDown() {
        let times = stride(from: 0.0, to: 30.0, by: 1.0 / 15).map { $0 }
        var gen = SeededGenerator(seed: 4)
        let h: [Double?] = times.map { t in
            let phase = t < 1 ? 0 : (t < 15.4 ? (t - 1) / 1.2 : 12 + (t - 15.4) / 3.6)
            return 0.5 + 0.5 * cos(2 * .pi * phase) + Double.random(in: -0.03...0.03, using: &gen)
        }
        let n = Rhythm.count(signals: [h], heights: [0], times: times)?.count ?? 0
        XCTAssertTrue((12...17).contains(n), "counted \(n) of 16")
    }

    func testRhythmFindsNothingInStillness() {
        let times = stride(from: 0.0, to: 10.0, by: 1.0 / 15).map { $0 }
        var gen = SeededGenerator(seed: 9)
        let x: [Double?] = times.map { _ in Double.random(in: -0.01...0.01, using: &gen) }
        XCTAssertTrue((Rhythm.count(signals: [x], times: times) ?? []).count <= 1)
    }

    /// A rep should land as the body nears the top, not at the bottom.
    func testRepLandsNearTheTop() {
        let times = stride(from: 0.0, to: 10.0, by: 1.0 / 15).map { $0 }
        // Height: rests high, dips once per second-and-a-half, tops at 2, 3.5, 5 … s.
        let height: [Double?] = times.map { t in t < 0.5 ? 1 : 0.5 + 0.5 * cos(2 * .pi * (t - 0.5) / 1.5) }
        let reps = Rhythm.count(signals: [height], heights: [0], times: times) ?? []
        XCTAssertGreaterThanOrEqual(reps.count, 5)
        // Each lands just before a top (2.0, 3.5, 5.0 …), never near a bottom.
        for r in reps {
            let phase = (r - 0.5).truncatingRemainder(dividingBy: 1.5)
            XCTAssertTrue(phase > 1.1 || phase < 0.05, "rep at \(r) is not near a top")
        }
    }

    func testHoldCountsUpFromWhenItStarts() {
        let r = RepResult(exercise: "Plank", value: 45, unit: .sec, countUp: true, activeStart: 4, activeEnd: 49)
        XCTAssertEqual(LookEvaluator.value(r, at: 2), 0)
        XCTAssertEqual(LookEvaluator.value(r, at: 14.5), 10)
        XCTAssertEqual(LookEvaluator.value(r, at: 60), 45)
        XCTAssertEqual(r.graphicLabel, "SEC")
    }

    /// Fidgeting, then a still hold from 4 s to 16 s, then getting up.
    func testHoldWindowSkipsGettingIntoPosition() {
        let step = 1.0 / 15
        let times = stride(from: 0.0, to: 20.0, by: step).map { $0 }
        var gen = SeededGenerator(seed: 5)
        let thumbs: [[Float]?] = times.map { t in
            let moving = t < 4 || t > 16
            return (0..<(36 * 64)).map { _ in moving ? Float.random(in: 0...1, using: &gen) : 0.5 + Float.random(in: -0.01...0.01, using: &gen) }
        }
        let w = MotionAnalyzer.holdWindow(poses: Array(repeating: nil, count: times.count), thumbs: thumbs, times: times, step: step, shape: .any)
        XCTAssertNotNil(w)
        XCTAssertEqual(w!.0, 4, accuracy: 0.6)
        XCTAssertEqual(w!.1, 16, accuracy: 0.6)
    }
}

/// Deterministic random numbers for tests.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
}

final class TimedClockTests: XCTestCase {
    func testWindowAndNumberAgreeSoTheClockNeverJumps() {
        var r = RepResult(exercise: "Plank", value: 9, unit: .sec)
        r.activeStart = 2.4; r.activeEnd = 10.7   // 8.3 s window, typed 9
        r.fitTimed(duration: 20)
        XCTAssertEqual(r.activeEnd! - r.activeStart!, r.value, accuracy: 0.001)
        // Counting down, every second shows for a full second and 0 lands on the end.
        var last = r.value + 1
        for i in 0...Int(r.value) {
            let v = LookEvaluator.value(r, at: r.activeStart! + Double(i) + 0.01)
            XCTAssertEqual(v, last - 1, "second \(i)")
            last = v
        }
    }

    func testDraggedWindowSetsTheNumber() {
        var r = RepResult(exercise: "Dead hang", value: 30, unit: .sec)
        r.setTimedWindow(start: 1.2, end: 9.9, duration: 15)
        XCTAssertEqual(r.value, 9)
        XCTAssertEqual(r.activeEnd!, 10.2, accuracy: 0.001)
    }

    func testWindowStaysInsideTheClip() {
        var r = RepResult(exercise: "Plank", value: 60, unit: .sec)
        r.activeStart = 5
        r.fitTimed(duration: 20)
        XCTAssertEqual(r.value, 15)
        XCTAssertEqual(r.activeEnd!, 20, accuracy: 0.001)
    }
}
