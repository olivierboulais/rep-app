import Foundation

/// The unit of the single result shown on the first-video preview.
enum ResultUnit: String, Codable, CaseIterable, Identifiable {
    case reps, seconds, kg

    var id: String { rawValue }
    /// Short word used in the field ("12 reps").
    var fieldLabel: String {
        switch self {
        case .reps: return "reps"
        case .seconds: return "sec"
        case .kg: return "kg"
        }
    }
    /// Word drawn in the graphic ("12 REPS").
    var graphicLabel: String { fieldLabel.uppercased() }
}

/// What the first-video preview edits. Stored on the project so the same
/// draft reopens in the preview, and so Studio edits are never overwritten.
struct QuickDraftInfo: Codable, Hashable {
    var exercise: String = ""
    /// nil until the person types a result. Never invented for personal clips.
    var result: Double? = nil
    var unit: ResultUnit = .reps
    var style: QuickTemplate = .editorial
    /// Set when the bundled sample clip is used: its rep times are known.
    var sample: String? = nil
    /// Rep times taken from a sample clip. Empty for personal clips.
    var sampleRepMarks: [Double] = []
    /// A sample hold whose timer follows the video (dead hang).
    var sampleLiveTimer = false
    /// Once Studio has been opened, the preview edits layers in place and never
    /// regenerates them, so manual marks, timing and positions survive.
    var studioOpened = false
}

/// Builds and updates the one-overlay draft used by the first-video flow.
/// Pure functions, shared by the preview, export and tests.
enum QuickDraft {
    /// Styles offered in the preview: the existing looks, minus the challenge card.
    static let styles: [QuickTemplate] = [.editorial, .broadcast, .performance, .minimal]

    static func newProject(asset: MediaAsset) -> Project {
        var project = Project(name: "New video")
        project.media = asset
        apply(QuickDraftInfo(), to: &project)
        return project
    }

    /// A draft on a bundled sample clip, with numbers that match the footage.
    static func newProject(asset: MediaAsset, sample: SampleClip) -> Project {
        var info = QuickDraftInfo()
        info.exercise = sample.title
        info.sample = sample.rawValue
        switch sample {
        case .pushups, .squat:
            info.unit = .reps
            info.sampleRepMarks = sample.repMarks
            info.result = Double(sample.repMarks.count)
        case .deadhang:
            info.unit = .seconds
            info.sampleLiveTimer = true
            info.result = asset.duration.rounded(.down)
        }
        var project = Project(name: sample.title)
        project.media = asset
        apply(info, to: &project)
        return project
    }

    static func graphicLabel(_ info: QuickDraftInfo) -> String {
        info.exercise.trimmingCharacters(in: .whitespaces).uppercased()
    }

    /// Where the single overlay sits for each style (9:16, normalized).
    static func center(for style: QuickTemplate) -> NormPoint {
        switch style {
        case .editorial: return NormPoint(x: 0.36, y: 0.74)
        case .broadcast: return NormPoint(x: 0.40, y: 0.12)
        case .performance: return NormPoint(x: 0.5, y: 0.5)
        case .minimal: return NormPoint(x: 0.26, y: 0.84)
        case .challenge: return NormPoint(x: 0.5, y: 0.8)
        }
    }

    /// The single number layer for a draft that hasn't been to Studio.
    static func primaryLayer(_ info: QuickDraftInfo, id: UUID = UUID()) -> WidgetLayer {
        let label = graphicLabel(info)
        var layer: WidgetLayer
        if info.unit == .reps, !info.sampleRepMarks.isEmpty {
            // Sample clip: each rep appears when it happens in the footage.
            layer = WidgetLayer(kind: .repCounter)
            layer.data.repMarks = info.sampleRepMarks
            layer.data.target = info.sampleRepMarks.count
            layer.data.label = label.isEmpty ? "REPS" : label
        } else if info.unit == .seconds, info.sampleLiveTimer {
            layer = WidgetLayer(kind: .stopwatch)
            layer.data.label = label
        } else {
            // A typed total is drawn as a static result, never as a live count.
            layer = WidgetLayer(kind: .weight)
            layer.data.manualValue = info.result
            layer.data.unit = info.unit.graphicLabel
            layer.data.label = label
        }
        layer.id = id
        layer.transform.center = center(for: info.style)
        return layer
    }

    /// The layer the preview's result field controls.
    static func primaryIndex(in project: Project) -> Int? {
        project.layers.firstIndex { [.weight, .repCounter, .stopwatch, .countdown, .challengeCard].contains($0.kind) }
    }

    /// True when the count comes from rep marks placed in Studio, so the
    /// preview shows it read-only instead of offering a typed total.
    static func countIsFromMarks(_ project: Project) -> Bool {
        guard let quick = project.quick, quick.studioOpened, let i = primaryIndex(in: project) else { return false }
        return project.layers[i].kind == .repCounter && !project.layers[i].data.repMarks.isEmpty
    }

    /// Applies the preview's values to a project.
    /// Before Studio: the overlay is rebuilt for the chosen style.
    /// After Studio: only values, label and the project style change; layers,
    /// positions, timing and rep marks are kept exactly as edited.
    static func apply(_ info: QuickDraftInfo, to project: inout Project) {
        var info = info
        let previous = project.quick

        // Editing a sample's number turns it into a typed total.
        if info.sample != nil, let old = previous, old.result != info.result || old.unit != info.unit {
            info.sampleRepMarks = []
            info.sampleLiveTimer = false
        }

        project.quick = info
        project.collection = info.style.collection
        let name = info.exercise.trimmingCharacters(in: .whitespaces)
        project.name = name.isEmpty ? "New video" : name

        if !info.studioOpened {
            let existingID = project.layers.first?.id ?? UUID()
            project.layers = [primaryLayer(info, id: existingID)]
            return
        }

        guard let i = primaryIndex(in: project) else { return }
        var layer = project.layers[i]
        layer.data.label = graphicLabel(info)
        switch layer.kind {
        case .weight:
            layer.data.manualValue = info.result
            layer.data.unit = info.unit.graphicLabel
        case .repCounter, .challengeCard:
            if layer.data.repMarks.isEmpty { layer.data.manualValue = info.result }
            if layer.data.label.isEmpty { layer.data.label = "REPS" }
        default:
            break
        }
        project.layers[i] = layer
    }
}
