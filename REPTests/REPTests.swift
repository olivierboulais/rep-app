import XCTest
@testable import REP

final class WidgetEvaluatorTests: XCTestCase {

    func testRepCountCountsMarksAtOrBeforePlayhead() {
        let marks = [1.0, 2.0, 3.5, 5.0]
        XCTAssertEqual(WidgetEvaluator.repCount(marks: marks, at: 0), 0)
        XCTAssertEqual(WidgetEvaluator.repCount(marks: marks, at: 1.0), 1)
        XCTAssertEqual(WidgetEvaluator.repCount(marks: marks, at: 3.4), 2)
        XCTAssertEqual(WidgetEvaluator.repCount(marks: marks, at: 10), 4)
    }

    func testScrubbingBackwardGivesTheSameValueAsPlayingForward() {
        var layer = WidgetLayer(kind: .repCounter)
        layer.data.repMarks = [0.5, 1.2, 2.4]
        let forward = WidgetEvaluator.display(for: layer, at: 2.0, mediaDuration: 3).primary
        _ = WidgetEvaluator.display(for: layer, at: 3.0, mediaDuration: 3)
        let backward = WidgetEvaluator.display(for: layer, at: 2.0, mediaDuration: 3).primary
        XCTAssertEqual(forward, "2")
        XCTAssertEqual(forward, backward)
    }

    func testCountdownIsDerivedFromVideoTime() {
        XCTAssertEqual(WidgetEvaluator.countdownRemaining(duration: 60, start: 10, at: 10), 60)
        XCTAssertEqual(WidgetEvaluator.countdownRemaining(duration: 60, start: 10, at: 40), 30)
        XCTAssertEqual(WidgetEvaluator.countdownRemaining(duration: 60, start: 10, at: 200), 0)
        XCTAssertEqual(WidgetEvaluator.countdownRemaining(duration: 60, start: 10, at: 0), 60, "Before it starts it stays full")
    }

    func testCountdownClockRoundsUp() {
        var layer = WidgetLayer(kind: .countdown)
        layer.data.countdownDuration = 10
        XCTAssertEqual(WidgetEvaluator.display(for: layer, at: 9.5, mediaDuration: 20).primary, "0:01")
        XCTAssertEqual(WidgetEvaluator.display(for: layer, at: 10, mediaDuration: 20).primary, "0:00")
    }

    func testStopwatch() {
        XCTAssertEqual(WidgetEvaluator.stopwatchElapsed(start: 5, at: 4), 0)
        XCTAssertEqual(WidgetEvaluator.clock(WidgetEvaluator.stopwatchElapsed(start: 5, at: 70.9)), "1:05")
    }

    func testVisibilityWindow() {
        var layer = WidgetLayer(kind: .text)
        layer.timing = WidgetTiming(start: 2, end: 4)
        XCTAssertFalse(WidgetEvaluator.isVisible(layer, at: 1.9))
        XCTAssertTrue(WidgetEvaluator.isVisible(layer, at: 2))
        XCTAssertTrue(WidgetEvaluator.isVisible(layer, at: 4))
        XCTAssertFalse(WidgetEvaluator.isVisible(layer, at: 4.1))
        layer.isVisible = false
        XCTAssertFalse(WidgetEvaluator.isVisible(layer, at: 3))
    }

    func testTypedResultIsShownWhenThereAreNoMarks() {
        var layer = WidgetLayer(kind: .repCounter)
        layer.data.manualValue = 32
        layer.data.target = 40
        let d = WidgetEvaluator.display(for: layer, at: 0, mediaDuration: 10)
        XCTAssertEqual(d.primary, "32")
        XCTAssertEqual(d.secondary, "/40")
        XCTAssertEqual(d.progress ?? 0, 0.8, accuracy: 0.0001)
    }

    func testAddAndRemoveMarksStaySorted() {
        var data = WidgetData()
        data.addMark(at: 3)
        data.addMark(at: 1)
        data.addMark(at: 2)
        XCTAssertEqual(data.repMarks, [1, 2, 3])
        data.removeLastMark(before: 2.5)
        XCTAssertEqual(data.repMarks, [1, 3])
    }
}

final class RhythmTests: XCTestCase {
    /// Reps peaking at 1, 3, 5 and 7 s (body height, rests low).
    private func reps(endingAt end: Double) -> Int {
        let times = Array(stride(from: 0.0, to: end, by: 1.0 / 15))
        let x: [Double?] = times.map { sin(2 * .pi * $0 / 2 - .pi / 2) }
        return Rhythm.count(signals: [x], heights: [0], times: times)?.count ?? 0
    }

    func testLastRepCountsWhenTheClipEndsSoonAfterIt() {
        // A rower's last finish at 7 s, clip stops at 7.3 s.
        XCTAssertEqual(reps(endingAt: 7.3), 4)
    }

    func testRepStillUnderWayAtTheEndDoesNotCount() {
        XCTAssertEqual(reps(endingAt: 6.9), 3)
    }
}

final class RepMarksTests: XCTestCase {
    func testAddingFillsAMissedRepInTheMiddle() {
        XCTAssertEqual(RepMarks.adding(to: [2, 4, 8, 10], duration: 11), [2, 4, 6, 8, 10])
    }

    func testAddingGoesWhereTheClipHasRoom() {
        // Room after the last rep.
        XCTAssertEqual(RepMarks.adding(to: [2, 4, 6], duration: 12), [2, 4, 6, 8])
        // No room after, room before.
        XCTAssertEqual(RepMarks.adding(to: [6, 8, 10], duration: 10.5), [4, 6, 8, 10])
    }

    func testStatsGivePaceAndSetTime() {
        let r = RepResult(exercise: "Rowing", value: 5, unit: .reps, repTimes: [2.5, 5, 7.5, 10, 12.5])
        let s = RepMarks.stats(r)
        XCTAssertEqual(s?.perMinute, 24)
        XCTAssertEqual(s?.setTime ?? 0, 12.5, accuracy: 0.001)
    }

    func testNoStatsWhenTheCountDisagreesWithTheTicks() {
        XCTAssertNil(RepMarks.stats(RepResult(exercise: "Rowing", value: 9, unit: .reps, repTimes: [1, 2, 3])))
    }
}

final class CanvasGeometryTests: XCTestCase {

    func testNormalizedRoundTrip() {
        let size = CGSize(width: 1080, height: 1920)
        let p = NormPoint(x: 0.25, y: 0.75)
        let points = CanvasGeometry.toPoints(p, in: size)
        XCTAssertEqual(points, CGPoint(x: 270, y: 1440))
        XCTAssertEqual(CanvasGeometry.toNormalized(points, in: size), p)
    }

    func testSamePositionOnPreviewAndExportCanvas() {
        let p = NormPoint(x: 0.3, y: 0.6)
        let preview = CGSize(width: 390, height: 693.33)
        let export = CGSize(width: 1080, height: 1920)
        let a = CanvasGeometry.toPoints(p, in: preview)
        let b = CanvasGeometry.toPoints(p, in: export)
        XCTAssertEqual(a.x / preview.width, b.x / export.width, accuracy: 0.0001)
        XCTAssertEqual(a.y / preview.height, b.y / export.height, accuracy: 0.0001)
    }

    func testFitNineBySixteen() {
        let fit = CanvasGeometry.fit(ratio: 9.0 / 16.0, in: CGSize(width: 390, height: 600))
        XCTAssertEqual(fit.height, 600, accuracy: 0.001)
        XCTAssertEqual(fit.width, 337.5, accuracy: 0.001)
    }

    func testSnapToCentre() {
        XCTAssertEqual(CanvasGeometry.snap(0.51).value, 0.5)
        XCTAssertTrue(CanvasGeometry.snap(0.51).snapped)
        XCTAssertFalse(CanvasGeometry.snap(0.6).snapped)
    }

    func testUnitScalesFromDesignSpace() {
        XCTAssertEqual(CanvasGeometry.unit(for: CGSize(width: 1080, height: 1920)), 1)
        XCTAssertEqual(CanvasGeometry.unit(for: CGSize(width: 540, height: 960)), 0.5)
    }
}

final class ChallengeLinkCodecTests: XCTestCase {

    func testRoundTrip() throws {
        let payload = ChallengePayload.demo
        let url = try ChallengeLinkCodec.url(for: payload)
        let decoded = try ChallengeLinkCodec.decode(url)
        XCTAssertEqual(decoded.challenge.id, payload.challenge.id)
        XCTAssertEqual(decoded.senderResult, 32)
        XCTAssertEqual(decoded.layers.count, payload.layers.count)
        XCTAssertEqual(decoded.collection, .broadcast)
    }

    func testCustomSchemeIsAccepted() throws {
        let url = try ChallengeLinkCodec.url(for: .demo)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.scheme = "rep"
        components.host = "c"
        components.path = ""
        XCTAssertNoThrow(try ChallengeLinkCodec.decode(components.url!))
    }

    func testRejectsOtherLinks() {
        XCTAssertThrowsError(try ChallengeLinkCodec.decode(URL(string: "https://example.org/c?p=abc")!))
    }

    /// A challenge can be shared before the sender has done it: the target travels, no result.
    func testSharesAChallengeWithoutAResult() throws {
        var payload = ChallengePayload.demo
        payload.senderResult = nil
        let decoded = try ChallengeLinkCodec.decode(try ChallengeLinkCodec.url(for: payload))
        XCTAssertNil(decoded.senderResult)
        XCTAssertEqual(decoded.challenge.suggestedTarget, payload.challenge.suggestedTarget)
    }

    /// A reply carries the responder's name and result under the original challenge id.
    func testReplyLinkRoundTrips() throws {
        var payload = ChallengePayload.demo
        payload.senderName = "Alex"
        payload.senderResult = 23
        payload.reply = true
        let url = try ChallengeLinkCodec.url(for: payload)
        XCTAssertEqual(url.host, "olivierboulais.github.io")
        let decoded = try ChallengeLinkCodec.decode(url)
        XCTAssertEqual(decoded.reply, true)
        XCTAssertEqual(decoded.senderResult, 23)
        XCTAssertEqual(decoded.challenge.id, payload.challenge.id)
        // The app's own scheme opens the same payload (the web page's Open in REP button).
        let scheme = URL(string: "rep://c?" + (URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery ?? ""))!
        XCTAssertEqual(try ChallengeLinkCodec.decode(scheme).senderName, "Alex")
    }

    func testScoreboardDoesNotAddTheSameReplyTwice() {
        let board = ChallengeBoard()
        let id = "test-" + UUID().uuidString
        board.record(challengeID: id, name: "Alex", result: 23)
        board.record(challengeID: id, name: "Alex", result: 23)
        board.record(challengeID: id, name: "Sam", result: 18)
        XCTAssertEqual(board.entries(for: id).count, 2)
        board.entries(for: id).forEach { board.remove($0.id) }
    }

    func testEveryTextureIsBundled() {
        for t in CustomChallenges.textures { XCTAssertNotNil(BundleMedia.image("cover-" + t), t) }
    }

    func testCustomChallengeFindsItsPhoto() {
        XCTAssertEqual(ChallengeItem.forExerciseInLibrary("push ups")?.id, "push-ups")
        XCTAssertEqual(ChallengeItem.forExerciseInLibrary("Muscle-up")?.id, "muscle-ups")
        XCTAssertNil(ChallengeItem.forExerciseInLibrary("Burpee ladder"))
    }

    func testRejectsGarbage() {
        let url = URL(string: "https://\(ChallengeLinkCodec.host)/c?p=not-base64-json")!
        XCTAssertThrowsError(try ChallengeLinkCodec.decode(url))
    }

    func testRejectsOutOfRangeValues() throws {
        var payload = ChallengePayload.demo
        payload.senderResult = -5
        XCTAssertThrowsError(try ChallengeLinkCodec.validate(payload))
        payload = .demo
        payload.layers[0].transform.center = NormPoint(x: 3, y: 0.5)
        XCTAssertThrowsError(try ChallengeLinkCodec.validate(payload))
    }

    func testRejectsWrongVersion() throws {
        var payload = ChallengePayload.demo
        payload.v = 99
        let url = try ChallengeLinkCodec.url(for: payload)
        XCTAssertThrowsError(try ChallengeLinkCodec.decode(url)) { error in
            XCTAssertEqual(error as? ChallengeLinkCodec.DecodeError, .unsupportedVersion)
        }
    }
}
