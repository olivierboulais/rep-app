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
}
