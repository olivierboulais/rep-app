import SwiftUI

/// Creative Studio (design v2/v3): the video fills the width, graphics are
/// independent layers you tap, drag, pinch and rotate. Playback stays secondary.
struct EditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: EditorModel

    @State private var showLibrary = false
    @State private var showInspector = false
    @State private var showLayers = false
    @State private var showStyle = false
    @State private var exporting: Project?

    init(project: Project, store: ProjectStore) {
        _model = State(initialValue: EditorModel(project: project, store: store))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.deepest.ignoresSafeArea()
            VStack(spacing: 10) {
                CanvasArea(model: model, onEdit: { showInspector = true })
                PlaybackBar(playback: model.playback)
                    .padding(.horizontal, 16)
                Spacer(minLength: 0)
                toolbar
            }
            topBar
                .padding(.horizontal, 12)
                .padding(.top, 4)
        }
        .onDisappear { model.playback.teardown() }
        .sheet(isPresented: $showLibrary) {
            LibrarySheet(collection: model.project.collection, accent: model.project.accent) { kind in
                model.add(kind)
                showLibrary = false
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(Theme.background)
        }
        .sheet(isPresented: $showInspector) {
            InspectorSheet(model: model)
                .presentationDetents([.height(330), .medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationBackground(Theme.background)
        }
        .sheet(isPresented: $showLayers) {
            LayersSheet(model: model)
                .presentationDetents([.medium])
                .presentationBackground(Theme.background)
        }
        .sheet(isPresented: $showStyle) {
            StyleSheet(model: model)
                .presentationDetents([.height(300)])
                .presentationBackground(Theme.background)
        }
        .fullScreenCover(item: $exporting) { project in
            ExportView(project: project)
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            IconCircleButton(systemImage: "chevron.left", accessibilityLabel: "Back", fill: Theme.deepest.opacity(0.6)) {
                model.save()
                dismiss()
            }
            Spacer()
            IconCircleButton(systemImage: "arrow.uturn.backward", accessibilityLabel: "Undo", fill: Theme.deepest.opacity(0.6),
                             tint: model.canUndo ? .white : Theme.textSecondary) { model.undo() }
            IconCircleButton(systemImage: "arrow.uturn.forward", accessibilityLabel: "Redo", fill: Theme.deepest.opacity(0.6),
                             tint: model.canRedo ? .white : Theme.textSecondary) { model.redo() }
            Button {
                model.playback.pause()
                model.save()
                exporting = model.project
            } label: {
                Text("Export").font(AppFont.label(14)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18).frame(height: 44).background(Theme.lime, in: Capsule())
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            Button { showLibrary = true } label: {
                Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                    .frame(width: 56, height: 52).background(Theme.lime, in: Capsule())
            }
            .accessibilityLabel("Add graphic")
            toolButton("circle.lefthalf.filled", "Style") { showStyle = true }
            toolButton("square.3.layers.3d", "Layers") { showLayers = true }
            toolButton("rectangle.dashed", model.showSafeAreas ? "Hide safe areas" : "Show safe areas",
                       active: model.showSafeAreas) { model.showSafeAreas.toggle() }
        }
        .padding(6)
        .background(Theme.background, in: Capsule())
        .overlay(Capsule().stroke(Theme.card, lineWidth: 1))
        .padding(.bottom, 6)
    }

    private func toolButton(_ icon: String, _ label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19))
                .foregroundStyle(active ? .white : Theme.textSecondary)
                .frame(width: 52, height: 52)
                .background(active ? Theme.card : .clear, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

// MARK: - Canvas

struct CanvasArea: View {
    @Bindable var model: EditorModel
    var onEdit: () -> Void

    @State private var dragStart: NormPoint?
    @State private var dragLayerID: UUID?
    @State private var pinchStart: Double?
    @State private var rotateStart: Double?
    @State private var snappedX = false
    @State private var snappedY = false

    var body: some View {
        GeometryReader { geo in
            let size = CanvasGeometry.fit(ratio: model.project.aspect.ratio, in: geo.size)
            let renderer = OverlayRenderer(canvasSize: size)
            ZStack(alignment: .topLeading) {
                PlayerLayerView(player: model.playback.player)
                OverlayCanvas(scene: model.scene, time: model.playback.currentTime)
                if model.showSafeAreas { SafeAreaGuides(size: size) }
                if snappedX { Rectangle().fill(Theme.lime).frame(width: 1, height: size.height).offset(x: size.width / 2) }
                if snappedY { Rectangle().fill(Theme.lime).frame(width: size.width, height: 1).offset(y: size.height / 2) }
                if let layer = model.selectedLayer, WidgetEvaluator.isVisible(layer, at: model.playback.currentTime) {
                    let rect = renderer.bounds(of: layer, scene: model.scene, at: model.playback.currentTime)
                    SelectionFrame(rect: rect, rotation: layer.transform.rotation)
                    SelectionToolbar(model: model, onEdit: onEdit)
                        .position(x: min(max(rect.midX, 130), size.width - 130), y: max(rect.minY - 44, 28))
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .contentShape(Rectangle())
            .gesture(dragGesture(renderer: renderer, size: size))
            .simultaneousGesture(pinchGesture)
            .simultaneousGesture(rotateGesture)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
    }

    private func dragGesture(renderer: OverlayRenderer, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let t = model.playback.currentTime
                if dragLayerID == nil {
                    // First touch: select what's under the finger.
                    if let hit = renderer.hitTest(value.startLocation, scene: model.scene, at: t) {
                        if model.selectedID != hit.id { model.selectedID = hit.id }
                        dragLayerID = hit.id
                        dragStart = hit.transform.center
                        model.checkpoint()
                    } else {
                        dragLayerID = UUID() // sentinel: background touch
                        dragStart = nil
                    }
                }
                guard let id = dragLayerID, let start = dragStart, model.selectedID == id else { return }
                var x = start.x + Double(value.translation.width / size.width)
                var y = start.y + Double(value.translation.height / size.height)
                let sx = CanvasGeometry.snap(x), sy = CanvasGeometry.snap(y)
                if sx.snapped != snappedX || sy.snapped != snappedY, sx.snapped || sy.snapped {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                x = sx.value; y = sy.value
                snappedX = sx.snapped; snappedY = sy.snapped
                model.update(id) { $0.transform.center = NormPoint(x: min(1, max(0, x)), y: min(1, max(0, y))) }
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height) > 4
                if dragStart == nil && !moved {
                    model.selectedID = nil // tap on empty canvas
                }
                if dragStart != nil { model.save() }
                dragLayerID = nil
                dragStart = nil
                snappedX = false
                snappedY = false
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard let id = model.selectedID, let layer = model.selectedLayer, !layer.isLocked else { return }
                if pinchStart == nil { pinchStart = layer.transform.scale; model.checkpoint() }
                let s = (pinchStart ?? 1) * Double(value.magnification)
                model.update(id) { $0.transform.scale = min(4, max(0.25, s)) }
            }
            .onEnded { _ in pinchStart = nil; model.save() }
    }

    private var rotateGesture: some Gesture {
        RotateGesture()
            .onChanged { value in
                guard let id = model.selectedID, let layer = model.selectedLayer, !layer.isLocked else { return }
                if rotateStart == nil { rotateStart = layer.transform.rotation; model.checkpoint() }
                var r = (rotateStart ?? 0) + value.rotation.radians
                if abs(r) < 0.05 { r = 0 } // snap upright
                model.update(id) { $0.transform.rotation = r }
            }
            .onEnded { _ in rotateStart = nil; model.save() }
    }
}

struct SelectionFrame: View {
    let rect: CGRect
    let rotation: Double

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).stroke(Theme.lime, lineWidth: 1.5)
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(.white).overlay(Circle().stroke(Theme.ink, lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .position(x: i % 2 == 0 ? 0 : rect.width + 12, y: i < 2 ? 0 : rect.height + 12)
            }
        }
        .frame(width: rect.width + 12, height: rect.height + 12)
        .rotationEffect(.radians(rotation))
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
    }
}

struct SelectionToolbar: View {
    @Bindable var model: EditorModel
    var onEdit: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: onEdit) {
                Text("Edit").font(AppFont.label(14)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14).frame(height: 40).background(Theme.lime, in: Capsule())
            }
            item("plus.square.on.square", "Duplicate") { model.duplicateSelected() }
            item("square.2.layers.3d.top.filled", "Bring forward") { model.bringForward() }
            item("lock", "Lock") { if let id = model.selectedID { model.toggleLock(id) } }
            item("trash", "Delete") { model.deleteSelected() }
        }
        .padding(4)
        .background(Theme.deepest.opacity(0.75), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 1))
    }

    private func item(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(.white).frame(width: 40, height: 40)
        }
        .accessibilityLabel(label)
    }
}

/// Shades the areas Reels/TikTok cover with their own buttons.
struct SafeAreaGuides: View {
    let size: CGSize
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(hex: 0xFF5A4F, opacity: 0.07)).frame(height: size.height * 0.11)
                .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0xFF5A4F, opacity: 0.5)).frame(height: 1) }
            Spacer()
            Rectangle().fill(Color(hex: 0xFF5A4F, opacity: 0.07)).frame(height: size.height * 0.2)
                .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0xFF5A4F, opacity: 0.5)).frame(height: 1) }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

// MARK: - Playback

struct PlaybackBar: View {
    @Bindable var playback: PlaybackController
    @State private var scrubbing = false

    var body: some View {
        HStack(spacing: 12) {
            IconCircleButton(systemImage: playback.isPlaying ? "pause.fill" : "play.fill",
                             accessibilityLabel: playback.isPlaying ? "Pause" : "Play", size: 36) { playback.togglePlay() }
            Slider(value: Binding(get: { playback.currentTime },
                                  set: { playback.seek(to: $0) }),
                   in: 0...max(0.1, playback.duration),
                   onEditingChanged: { editing in if editing { playback.pause() } })
            .tint(.white)
            Text("\(WidgetEvaluator.clock(playback.currentTime)) / \(WidgetEvaluator.clock(playback.duration))")
                .font(AppFont.caption(12)).monospacedDigit().foregroundStyle(Theme.textSecondary)
        }
    }
}
