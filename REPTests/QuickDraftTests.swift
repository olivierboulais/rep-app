import XCTest
@testable import REP

final class QuickDraftTests: XCTestCase {
    private let clip = MediaAsset(fileName: "clip.mp4", duration: 18)

    private func display(_ project: Project, at time: Double) -> WidgetDisplay {
        let i = QuickDraft.primaryIndex(in: project)!
        return WidgetEvaluator.display(for: project.layers[i], at: time, mediaDuration: 18)
    }

    func testPersonalClipStartsWithOneOverlayAndNoResult() {
        let project = QuickDraft.newProject(asset: clip)
        XCTAssertEqual(project.layers.count, 1)
        XCTAssertNil(project.quick?.result)
        XCTAssertEqual(display(project, at: 5).primary, WidgetEvaluator.placeholder, "No number until one is typed")
    }

    func testTypedResultIsStaticNeverALiveCount() {
        var project = QuickDraft.newProject(asset: clip)
        var info = project.quick!
        info.exercise = "Push-ups"
        info.result = 12
        QuickDraft.apply(info, to: &project)
        XCTAssertEqual(display(project, at: 0).primary, "12")
        XCTAssertEqual(display(project, at: 9).primary, "12")
        XCTAssertEqual(display(project, at: 18).primary, "12")
        XCTAssertEqual(display(project, at: 0).secondary, "REPS")
        XCTAssertEqual(display(project, at: 0).label, "PUSH-UPS")
        XCTAssertTrue(project.layers[0].data.repMarks.isEmpty)
    }

    func testSecondsResult() {
        var project = QuickDraft.newProject(asset: clip)
        var info = project.quick!
        info.result = 20
        info.unit = .seconds
        QuickDraft.apply(info, to: &project)
        XCTAssertEqual(display(project, at: 3).primary, "20")
        XCTAssertEqual(display(project, at: 3).secondary, "SEC")
    }

    func testSampleClipCountsRepsWhenTheyHappen() {
        let asset = MediaAsset(fileName: "pushups.mp4", duration: 16)
        let project = QuickDraft.newProject(asset: asset, sample: .pushups)
        let marks = SampleClip.pushups.repMarks
        XCTAssertEqual(project.quick?.result, Double(marks.count))
        XCTAssertEqual(display(project, at: 0).primary, "0")
        XCTAssertEqual(display(project, at: marks[2]).primary, "3")
        XCTAssertEqual(display(project, at: 16).primary, "\(marks.count)")
    }

    func testEditingASampleResultBecomesStatic() {
        let asset = MediaAsset(fileName: "pushups.mp4", duration: 16)
        var project = QuickDraft.newProject(asset: asset, sample: .pushups)
        var info = project.quick!
        info.result = 25
        QuickDraft.apply(info, to: &project)
        XCTAssertEqual(display(project, at: 1).primary, "25", "A typed number is shown as typed, not animated")
        XCTAssertTrue(project.layers.allSatisfy { $0.data.repMarks.isEmpty })
    }

    func testStyleSwitchBeforeStudioRebuildsTheOverlay() {
        var project = QuickDraft.newProject(asset: clip)
        var info = project.quick!
        info.result = 12
        QuickDraft.apply(info, to: &project)
        let id = project.layers[0].id
        info.style = .broadcast
        QuickDraft.apply(info, to: &project)
        XCTAssertEqual(project.collection, .broadcast)
        XCTAssertEqual(project.layers.count, 1)
        XCTAssertEqual(project.layers[0].id, id, "Same layer, no churn")
        XCTAssertEqual(project.layers[0].transform.center, QuickDraft.center(for: .broadcast))
        XCTAssertEqual(display(project, at: 0).primary, "12")
    }

    func testStudioEditsSurviveStyleAndResultChanges() {
        var project = QuickDraft.newProject(asset: clip)
        var info = project.quick!
        info.exercise = "Squat"
        info.result = 8
        info.studioOpened = true
        QuickDraft.apply(info, to: &project)

        // Studio: move the layer, change its timing, add a second layer.
        project.layers[0].transform.center = NormPoint(x: 0.2, y: 0.3)
        project.layers[0].timing = WidgetTiming(start: 2, end: 10)
        var text = WidgetLayer(kind: .text)
        text.data.text = "LEG DAY"
        text.zIndex = 1
        project.layers.append(text)
        let studioLayers = project.layers

        info.style = .minimal
        info.result = 9
        QuickDraft.apply(info, to: &project)

        XCTAssertEqual(project.layers.count, 2)
        XCTAssertEqual(project.layers[0].transform, studioLayers[0].transform)
        XCTAssertEqual(project.layers[0].timing, studioLayers[0].timing)
        XCTAssertEqual(project.layers[1], studioLayers[1])
        XCTAssertEqual(project.collection, .minimal)
        XCTAssertEqual(display(project, at: 5).primary, "9")
    }

    func testStudioRepMarksAreKept() {
        var project = QuickDraft.newProject(asset: clip)
        var info = project.quick!
        info.studioOpened = true
        QuickDraft.apply(info, to: &project)
        var counter = WidgetLayer(kind: .repCounter)
        counter.data.repMarks = [1, 2, 3]
        project.layers = [counter]
        XCTAssertTrue(QuickDraft.countIsFromMarks(project))

        info.result = 50
        QuickDraft.apply(info, to: &project)
        XCTAssertEqual(project.layers[0].data.repMarks, [1, 2, 3])
        XCTAssertEqual(display(project, at: 18).primary, "3", "Marks win over a typed total")
    }

    func testOlderProjectFilesStillLoad() throws {
        var project = Project(name: "Old")
        project.layers = [WidgetLayer(kind: .repCounter)]
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(project)) as! [String: Any]
        json.removeValue(forKey: "quick")
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertNil(decoded.quick)
        XCTAssertEqual(decoded.layers.count, 1)
    }
}
