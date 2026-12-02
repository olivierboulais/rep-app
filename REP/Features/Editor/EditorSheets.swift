import SwiftUI

// MARK: - Inspector (Data · Style · Timing)

/// Compact bottom sheet that keeps the canvas visible (design v3 §07).
struct InspectorSheet: View {
    @Bindable var model: EditorModel
    @State private var tab: Tab = .data

    enum Tab: String, CaseIterable { case data = "Data", style = "Style", timing = "Timing" }

    var body: some View {
        Group {
            if let id = model.selectedID, let layer = model.binding(for: id) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(layer.wrappedValue.kind.title).font(AppFont.label(18))
                        Spacer()
                        HStack(spacing: 0) {
                            ForEach(Tab.allCases, id: \.self) { t in
                                Button { tab = t } label: {
                                    Text(t.rawValue).font(AppFont.label(14))
                                        .foregroundStyle(tab == t ? Theme.ink : Theme.textSecondary)
                                        .padding(.horizontal, 14).frame(height: 38)
                                        .background(tab == t ? Theme.lime : .clear, in: Capsule())
                                }
                            }
                        }
                        .padding(3).background(Theme.card, in: Capsule())
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            switch tab {
                            case .data: DataTab(model: model, layer: layer)
                            case .style: StyleTab(model: model, layer: layer)
                            case .timing: TimingTab(model: model, layer: layer)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            } else {
                VStack(spacing: 8) {
                    Text("Nothing selected").font(AppFont.label(16))
                    Text("Tap a graphic on the video to edit it.").font(AppFont.body()).foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}

private struct DataTab: View {
    @Bindable var model: EditorModel
    @Binding var layer: WidgetLayer

    var body: some View {
        switch layer.kind {
        case .repCounter, .challengeCard:
            let count = WidgetEvaluator.display(for: layer, at: model.playback.currentTime, mediaDuration: model.playback.duration)
            HStack(spacing: 10) {
                field("Count now", value: count.primary + (layer.data.repMarks.isEmpty ? "" : " marks"))
                stepperField("Target", value: Binding(get: { layer.data.target ?? 0 },
                                                      set: { layer.data.target = $0 == 0 ? nil : $0 }), range: 0...999)
            }
            if layer.data.repMarks.isEmpty {
                stepperField("Result (typed)", value: Binding(get: { Int(layer.data.manualValue ?? 0) },
                                                             set: { layer.data.manualValue = Double($0) }), range: 0...9999)
            }
            Button { model.markRep() } label: {
                Label("Mark rep at \(WidgetEvaluator.clock(model.playback.currentTime))", systemImage: "plus")
                    .font(AppFont.label(16)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity).frame(height: 54).background(Theme.lime, in: Capsule())
            }
            HStack {
                Text("\(layer.data.repMarks.count) rep marks. The counter shows how many sit before the playhead, so scrubbing and export always match.")
                    .font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                Spacer()
                if !layer.data.repMarks.isEmpty {
                    Button("Undo mark") { model.removeLastMark() }.font(AppFont.label(13))
                }
            }
            textField("Label", text: $layer.data.label)
            if layer.kind == .challengeCard { textField("Call to action", text: $layer.data.headline) }

        case .countdown:
            stepperField("Length (seconds)", value: Binding(get: { Int(layer.data.countdownDuration) },
                                                            set: { layer.data.countdownDuration = Double($0) }), range: 1...3600)
            textField("Label", text: $layer.data.label)
        case .stopwatch:
            textField("Label", text: $layer.data.label)
            Text("Counts up from when the graphic appears. Set that in Timing.").font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
        case .weight:
            stepperField("Weight", value: Binding(get: { Int(layer.data.manualValue ?? 0) },
                                                  set: { layer.data.manualValue = Double($0) }), range: 0...1000)
            textField("Unit", text: $layer.data.unit)
            textField("Exercise", text: $layer.data.label)
        case .text:
            textField("Text", text: $layer.data.text)
        case .progressBar:
            Text("Fills from when it appears to when it ends. Set that in Timing.").font(AppFont.body()).foregroundStyle(Theme.textSecondary)
        }
    }

    private func field(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
            Text(value).font(AppFont.number(24))
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct StyleTab: View {
    @Bindable var model: EditorModel
    @Binding var layer: WidgetLayer

    var body: some View {
        Text("Graphics style").font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Chip(title: "Video default", isSelected: layer.collection == nil) { layer.collection = nil }
                ForEach(GraphicsCollection.allCases) { c in
                    Chip(title: c.title, isSelected: layer.collection == c) { layer.collection = c }
                }
            }
        }
        .scrollIndicators(.hidden)
        Text("Colour").font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
        HStack(spacing: 12) {
            ForEach(RGBAColor.swatches, id: \.self) { swatch in
                Button { layer.color = swatch } label: {
                    Circle().fill(Color(swatch)).frame(width: 40, height: 40)
                        .overlay(Circle().stroke(.white, lineWidth: (layer.color ?? model.project.accent) == swatch ? 3 : 0).padding(-4))
                }
                .accessibilityLabel("Colour")
            }
        }
        HStack {
            Text("Opacity").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary).frame(width: 64, alignment: .leading)
            Slider(value: $layer.opacity, in: 0.2...1)
            Text("\(Int(layer.opacity * 100))%").font(AppFont.caption(13)).monospacedDigit().frame(width: 44)
        }
        HStack {
            Text("Size").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary).frame(width: 64, alignment: .leading)
            Slider(value: $layer.transform.scale, in: 0.25...4)
        }
    }
}

private struct TimingTab: View {
    @Bindable var model: EditorModel
    @Binding var layer: WidgetLayer

    var body: some View {
        let duration = max(0.1, model.playback.duration)
        HStack(spacing: 10) {
            timeBox("Shows from", WidgetEvaluator.clock(layer.timing.start)) {
                layer.timing.start = model.playback.currentTime
            }
            timeBox("Until", layer.timing.end.map { WidgetEvaluator.clock($0) } ?? "End") {
                layer.timing.end = max(layer.timing.start, model.playback.currentTime)
            }
        }
        if layer.timing.end != nil {
            Button("Show until the end") { layer.timing.end = nil }.font(AppFont.label(13))
        }
        Slider(value: $layer.timing.start, in: 0...duration) { Text("Start") }
        if !layer.data.repMarks.isEmpty {
            Text("\(layer.data.repMarks.count) rep marks at: " + layer.data.repMarks.prefix(12).map { String(format: "%.1fs", $0) }.joined(separator: ", "))
                .font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
        }
    }

    private func timeBox(_ title: String, _ value: String, setToPlayhead: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
            Text(value).font(AppFont.number(22))
            Button("Set to playhead", action: setToPlayhead).font(AppFont.label(13))
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

private func textField(_ title: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
        TextField(title, text: text).font(AppFont.label(16))
            .padding(.horizontal, 14).frame(height: 46)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

private func stepperField(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
    Stepper(value: value, in: range) {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
            Text(value.wrappedValue == 0 && title == "Target" ? "None" : "\(value.wrappedValue)").font(AppFont.number(22))
        }
    }
    .padding(14)
    .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
}

// MARK: - Graphics library

/// Browse and add graphics. Thumbnails are drawn by the real renderer.
struct LibrarySheet: View {
    let collection: GraphicsCollection
    let accent: RGBAColor
    let onAdd: (WidgetKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Graphics").font(AppFont.title(24))
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                    ForEach(WidgetKind.allCases) { kind in
                        Button { onAdd(kind) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                GraphicPreview(scene: sample(kind), time: 5)
                                    .frame(height: 200)
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                                Text(kind.title).font(AppFont.label(14)).foregroundStyle(.white)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
    }

    private func sample(_ kind: WidgetKind) -> OverlayScene {
        var layer = WidgetLayer(kind: kind)
        switch kind {
        case .repCounter: layer.data.manualValue = 24; layer.data.target = 32
        case .countdown: layer.data.label = "REST"; layer.data.countdownDuration = 45
        case .stopwatch: layer.data.label = "TIME"
        case .weight: layer.data.manualValue = 100; layer.data.unit = "kg"; layer.data.label = "SQUAT"
        case .text: layer.data.text = "YOUR TURN."
        case .progressBar: layer.timing.end = 10
        case .challengeCard: layer.data.manualValue = 32; layer.data.label = "PUSH-UPS"; layer.transform.scale = 0.9
        }
        return OverlayScene(layers: [layer], collection: collection, accent: accent, duration: 10)
    }
}

// MARK: - Layers

struct LayersSheet: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Layers").font(AppFont.title(24))
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.project.sortedLayers.reversed()) { layer in
                        HStack(spacing: 12) {
                            Button { model.selectedID = layer.id } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(layer.kind.title).font(AppFont.label(15)).foregroundStyle(.white)
                                    Text((layer.collection ?? model.project.collection).title).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            IconCircleButton(systemImage: layer.isVisible ? "eye" : "eye.slash", accessibilityLabel: "Show or hide", size: 40, fill: Theme.raised) {
                                model.toggleVisible(layer.id)
                            }
                            IconCircleButton(systemImage: layer.isLocked ? "lock.fill" : "lock.open", accessibilityLabel: "Lock or unlock", size: 40, fill: Theme.raised) {
                                model.toggleLock(layer.id)
                            }
                        }
                        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
                        .background(model.selectedID == layer.id ? Theme.raised : Theme.card, in: RoundedRectangle(cornerRadius: Theme.rowRadius))
                    }
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Video style

/// Collection and accent for the whole video.
struct StyleSheet: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Video style").font(AppFont.title(24))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(GraphicsCollection.allCases) { c in
                        Chip(title: c.title, isSelected: model.project.collection == c) { model.setCollection(c) }
                    }
                }
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 12) {
                ForEach(RGBAColor.swatches, id: \.self) { swatch in
                    Button { model.setAccent(swatch) } label: {
                        Circle().fill(Color(swatch)).frame(width: 44, height: 44)
                            .overlay(Circle().stroke(.white, lineWidth: model.project.accent == swatch ? 3 : 0).padding(-4))
                    }
                    .accessibilityLabel("Accent colour")
                }
            }
            Toggle("Original audio", isOn: Binding(
                get: { model.project.media?.audioEnabled ?? true },
                set: { model.project.media?.audioEnabled = $0; model.save() }))
            .font(AppFont.label(15)).tint(Theme.lime)
        }
        .padding(16)
    }
}
