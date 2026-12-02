import Foundation

/// Short sample clips bundled with the app so every flow can be tried
/// without your own footage (simulator, browser preview, first launch).
/// They are clearly labelled "SAMPLE CLIP" in the video itself.
enum SampleClip: String, CaseIterable, Identifiable {
    case pushups, squat, deadhang

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pushups: return "Push-ups"
        case .squat: return "Squat"
        case .deadhang: return "Dead hang"
        }
    }

    var bundleURL: URL? { Bundle.main.url(forResource: rawValue, withExtension: "mp4") }

    /// Times at which a rep happens in the clip (bottom of each rep), in seconds.
    /// These match the motion in the bundled footage.
    var repMarks: [Double] {
        switch self {
        case .pushups: return (0..<10).map { 0.8 + Double($0) * 1.6 }
        case .squat: return (0..<8).map { 1.0 + Double($0) * 2.0 }
        case .deadhang: return []
        }
    }

    var challenge: Challenge? {
        switch self {
        case .pushups: return Challenge.library.first { $0.id == "push-ups" }
        case .squat: return Challenge.library.first { $0.id == "squats" }
        case .deadhang: return Challenge.library.first { $0.id == "dead-hang" }
        }
    }
}

/// Builds the demo projects shown on first launch.
enum DemoContent {
    static let seededKey = "REPDemoSeeded"

    static func projects(with media: [SampleClip: MediaAsset]) -> [Project] {
        var result: [Project] = []
        let now = Date()

        if let asset = media[.squat] {
            var p = Project(name: "Squat · 100 kg")
            p.media = asset
            p.collection = .editorial
            var weight = WidgetLayer(kind: .weight)
            weight.data.manualValue = 100
            weight.data.unit = "kg"
            weight.data.label = "SQUAT"
            weight.transform.center = NormPoint(x: 0.36, y: 0.72)
            var reps = WidgetLayer(kind: .repCounter)
            reps.data.label = "REPS"
            reps.data.repMarks = SampleClip.squat.repMarks
            reps.data.target = 8
            reps.transform.center = NormPoint(x: 0.30, y: 0.14)
            reps.transform.scale = 0.55
            reps.zIndex = 1
            p.layers = [weight, reps]
            p.createdAt = now.addingTimeInterval(-86_400 * 3)
            p.updatedAt = p.createdAt
            result.append(p)
        }

        if let asset = media[.deadhang] {
            var p = Project(name: "Dead hang · 20 s")
            p.media = asset
            p.collection = .performance
            var clock = WidgetLayer(kind: .stopwatch)
            clock.data.label = "DEAD HANG"
            clock.transform.center = NormPoint(x: 0.5, y: 0.78)
            p.layers = [clock]
            p.createdAt = now.addingTimeInterval(-3_600 * 5)
            p.updatedAt = p.createdAt
            result.append(p)
        }

        if let asset = media[.pushups] {
            var p = Project(name: "Push-ups")
            p.media = asset
            p.collection = .editorial
            var reps = WidgetLayer(kind: .repCounter)
            reps.data.label = "REPS"
            reps.data.repMarks = SampleClip.pushups.repMarks
            reps.data.target = 12
            reps.transform.center = NormPoint(x: 0.34, y: 0.72)
            var bar = WidgetLayer(kind: .progressBar)
            bar.data.label = ""
            bar.transform.center = NormPoint(x: 0.5, y: 0.92)
            bar.zIndex = 1
            p.layers = [reps, bar]
            p.createdAt = now.addingTimeInterval(-600)
            p.updatedAt = p.createdAt
            result.append(p)
        }
        return result
    }

    /// Self-reported attempts. The dead hang shows a record: 15 s, then 20 s.
    static func attempts(projects: [Project]) -> [ChallengeAttempt] {
        let now = Date()
        let hang = projects.first { $0.name.hasPrefix("Dead hang") }?.id
        let push = projects.first { $0.name == "Push-ups" }?.id
        return [
            ChallengeAttempt(challengeID: "dead-hang", projectID: nil, result: 15,
                             completedAt: now.addingTimeInterval(-86_400 * 21), isPersonalRecord: true),
            ChallengeAttempt(challengeID: "dead-hang", projectID: hang, result: 20,
                             completedAt: now.addingTimeInterval(-3_600 * 5), isPersonalRecord: true),
            ChallengeAttempt(challengeID: "push-ups", projectID: push, result: 10,
                             completedAt: now.addingTimeInterval(-86_400 * 9), isPersonalRecord: true),
        ]
    }
}
