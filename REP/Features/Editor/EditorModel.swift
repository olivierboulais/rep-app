import SwiftUI
import Observation

/// State for Creative Studio: the project being edited, selection, undo and playback.
@MainActor
@Observable
final class EditorModel {
    var project: Project
    var selectedID: UUID?
    var showSafeAreas = true
    let playback = PlaybackController()

    private var undoStack: [[WidgetLayer]] = []
    private var redoStack: [[WidgetLayer]] = []
    private let store: ProjectStore

    init(project: Project, store: ProjectStore) {
        self.project = project
        self.store = store
        if let media = project.media {
            playback.load(url: store.media.url(for: media.fileName))
        }
    }

    var scene: OverlayScene { OverlayScene(project: project) }

    var selectedLayer: WidgetLayer? {
        guard let selectedID else { return nil }
        return project.layers.first { $0.id == selectedID }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    // MARK: Undo

    /// Call before a change you want to be undoable.
    func checkpoint() {
        undoStack.append(project.layers)
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(project.layers)
        project.layers = last
        save()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project.layers)
        project.layers = next
        save()
    }

    // MARK: Layers

    func binding(for id: UUID) -> Binding<WidgetLayer>? {
        guard project.layers.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { [weak self] in self?.project.layers.first { $0.id == id } ?? WidgetLayer(kind: .text) },
            set: { [weak self] newValue in
                guard let self, let i = self.project.layers.firstIndex(where: { $0.id == id }) else { return }
                self.project.layers[i] = newValue
                self.save()
            }
        )
    }

    func update(_ id: UUID, _ change: (inout WidgetLayer) -> Void) {
        guard let i = project.layers.firstIndex(where: { $0.id == id }) else { return }
        change(&project.layers[i])
    }

    func add(_ kind: WidgetKind) {
        checkpoint()
        var layer = WidgetLayer(kind: kind)
        layer.zIndex = project.nextZIndex
        layer.timing.start = 0
        switch kind {
        case .countdown: layer.data.label = "REST"; layer.timing.start = playback.currentTime
        case .stopwatch: layer.data.label = "TIME"; layer.timing.start = playback.currentTime
        case .weight: layer.data.label = "DEADLIFT"; layer.data.manualValue = 100; layer.data.unit = "kg"
        case .text: layer.data.text = "YOUR TURN."
        case .progressBar: layer.transform.center = NormPoint(x: 0.5, y: 0.88)
        case .challengeCard: layer.data.manualValue = 20; layer.data.label = "PUSH-UPS"; layer.transform.center = NormPoint(x: 0.5, y: 0.78)
        case .repCounter: break
        }
        project.layers.append(layer)
        selectedID = layer.id
        save()
    }

    func duplicateSelected() {
        guard let layer = selectedLayer else { return }
        checkpoint()
        var copy = layer
        copy.id = UUID()
        copy.zIndex = project.nextZIndex
        copy.transform.center = NormPoint(x: min(0.95, layer.transform.center.x + 0.04), y: min(0.95, layer.transform.center.y + 0.04))
        project.layers.append(copy)
        selectedID = copy.id
        save()
    }

    func deleteSelected() {
        guard let id = selectedID else { return }
        checkpoint()
        project.layers.removeAll { $0.id == id }
        selectedID = nil
        save()
    }

    func bringForward() {
        guard let id = selectedID else { return }
        checkpoint()
        let top = project.nextZIndex
        update(id) { $0.zIndex = top }
        save()
    }

    func toggleLock(_ id: UUID) {
        checkpoint()
        update(id) { $0.isLocked.toggle() }
        if selectedLayer?.isLocked == true { selectedID = nil }
        save()
    }

    func toggleVisible(_ id: UUID) {
        checkpoint()
        update(id) { $0.isVisible.toggle() }
        save()
    }

    /// The rep-sync tool: adds a rep mark at the current playhead (PRD §9, feedback V3 §07).
    func markRep() {
        guard let id = selectedID else { return }
        checkpoint()
        let t = playback.currentTime
        update(id) { $0.data.addMark(at: t) }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        save()
    }

    func removeLastMark() {
        guard let id = selectedID else { return }
        checkpoint()
        let t = playback.currentTime
        update(id) { $0.data.removeLastMark(before: t) }
        save()
    }

    func setCollection(_ collection: GraphicsCollection) {
        checkpoint()
        project.collection = collection
        save()
    }

    func setAccent(_ color: RGBAColor) {
        checkpoint()
        project.accent = color
        save()
    }

    func save() { store.save(project) }
}
