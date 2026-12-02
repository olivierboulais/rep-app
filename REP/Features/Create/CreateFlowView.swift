import SwiftUI
import PhotosUI

/// Quick Create and the entry to Creative Studio (design v3 §03).
/// Clip → Quick or Studio → template → your numbers → preview → export.
/// Challenges skip the mode choice; remixes also skip the template (the sender's design is kept).
struct CreateFlowView: View {
    let context: CreateContext

    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    enum Step { case pick, mode, template, numbers, preview }

    @State private var step: Step = .pick
    @State private var pickerItem: PhotosPickerItem?
    @State private var isImporting = false
    @State private var importError: String?
    @State private var asset: MediaAsset?

    @State private var template: QuickTemplate = .editorial
    @State private var exercise = "Push-ups"
    @State private var result: Double = 20
    @State private var hasTarget = false
    @State private var target: Int = 30
    @State private var accent: RGBAColor = .lime

    @State private var playback = PlaybackController()
    @State private var exportProject: Project?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                header
                switch step {
                case .pick: pickStep
                case .mode: modeStep
                case .template: templateStep
                case .numbers: numbersStep
                case .preview: previewStep
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .onAppear(perform: applyContext)
        .onDisappear { playback.teardown() }
        .fullScreenCover(item: $exportProject) { project in
            ExportView(project: project) { dismiss() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            if step == .pick {
                IconCircleButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
            } else {
                IconCircleButton(systemImage: "chevron.left", accessibilityLabel: "Back") { goBack() }
            }
            Spacer()
            Text(stepCaption).font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
    }

    private var stepCaption: String {
        switch step {
        case .pick: return context.remix != nil ? "Make it yours" : (context.challenge?.title ?? "New video")
        case .mode: return "New video"
        case .template: return "Step 1 of 3"
        case .numbers: return "Step 2 of 3"
        case .preview: return "Step 3 of 3 · Preview"
        }
    }

    private func goBack() {
        playback.pause()
        switch step {
        case .pick: dismiss()
        case .mode: step = .pick
        case .template: step = context.challenge == nil ? .mode : .pick
        case .numbers: step = context.remix != nil ? .pick : .template
        case .preview: step = .numbers
        }
    }

    // MARK: Steps

    private var pickStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(context.remix != nil ? "Add your clip" : "Pick your clip").font(AppFont.title(28))
            if let remix = context.remix {
                Text("You'll use \(remix.senderName ?? "their") design and rules. Add your clip, then your number.")
                    .font(AppFont.body()).foregroundStyle(Theme.textSecondary)
            }
            PhotosPicker(selection: $pickerItem, matching: .videos, preferredItemEncoding: .current) {
                VStack(spacing: 12) {
                    Image(systemName: isImporting ? "hourglass" : "photo.on.rectangle").font(.system(size: 28))
                    Text(isImporting ? "Importing…" : "Choose a video from Photos").font(AppFont.label(16))
                }
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .background(Theme.lime, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
            .disabled(isImporting)
            .onChange(of: pickerItem) { _, item in importClip(item) }

            VStack(alignment: .leading, spacing: 10) {
                Text("No clip handy? Try a sample").font(AppFont.label(15))
                HStack(spacing: 8) {
                    ForEach(SampleClip.allCases) { clip in
                        Chip(title: clip.title, isSelected: false) { useSample(clip) }
                            .disabled(isImporting)
                    }
                }
            }
            .padding(.top, 6)

            Text("Recording inside REP comes in a later build. For now, film with the Camera app and import here.")
                .font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
            if let importError {
                Text(importError).font(AppFont.caption(13)).foregroundStyle(.orange)
            }
            Spacer()
        }
    }

    private var modeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How do you want to make it?").font(AppFont.label(18))
            Button { step = .template } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Quick Create").font(AppFont.title(24))
                        Spacer()
                        Text("Under a minute").font(AppFont.label(12)).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Theme.ink, in: Capsule()).foregroundStyle(Theme.lime)
                    }
                    Text("Pick a template, type your numbers, export. Graphics place themselves.").font(AppFont.body())
                }
                .foregroundStyle(Theme.ink)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.lime, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
            Button { openStudio() } label: {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Creative Studio").font(AppFont.title(24))
                    Text("Every layer, every style, rep-by-rep timing. Same graphics, full control.")
                        .font(AppFont.body()).foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(.white)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
            Spacer()
            Text("You can switch to Studio at any point. Nothing is lost.")
                .font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary).frame(maxWidth: .infinity)
        }
    }

    private var templateStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pick a template").font(AppFont.title(26))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(QuickTemplate.allCases) { item in
                        Button { template = item } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                GraphicPreview(scene: previewScene(for: item), time: 1_000)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(template == item ? Theme.lime : .clear, lineWidth: 3))
                                Text(item.title).font(AppFont.label(13)).foregroundStyle(.white)
                            }
                        }
                    }
                }
            }
            PillButton(title: "Use \(template.title)") { step = .numbers }
                .padding(.bottom, 8)
        }
    }

    private var numbersStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                ClipThumbnail(url: asset.map { store.media.url(for: $0.fileName) })
                OverlayCanvas(scene: draftScene, time: 1_000)
            }
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .frame(maxHeight: 300)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .frame(maxWidth: .infinity)

            Text("Your numbers").font(AppFont.title(22))

            if context.challenge == nil && context.remix == nil {
                TextField("Exercise", text: $exercise)
                    .font(AppFont.label(16))
                    .padding(.horizontal, 18).frame(height: 52)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.rowRadius))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                    Text("\(WidgetEvaluator.number(result)) \(unitLabel)").font(AppFont.number(30))
                }
                Spacer()
                IconCircleButton(systemImage: "minus", accessibilityLabel: "One less", size: 48, fill: Theme.raised) { result = max(0, result - 1) }
                IconCircleButton(systemImage: "plus", accessibilityLabel: "One more", size: 48, fill: Theme.raised) { result += 1 }
            }
            .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Target", isOn: $hasTarget).font(AppFont.caption(12)).tint(Theme.lime)
                    if hasTarget {
                        Stepper(value: $target, in: 1...999) { Text("\(target)").font(AppFont.number(22)) }
                    }
                }
                .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 8) {
                    Text("Colour").font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 8) {
                        ForEach(RGBAColor.swatches, id: \.self) { swatch in
                            Button { accent = swatch } label: {
                                Circle().fill(Color(swatch)).frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(.white, lineWidth: accent == swatch ? 2 : 0).padding(-3))
                            }
                            .accessibilityLabel("Colour")
                        }
                    }
                }
                .padding(14).frame(maxHeight: .infinity, alignment: .top).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
            PillButton(title: "Preview") {
                if let asset { playback.load(url: store.media.url(for: asset.fileName)) }
                step = .preview
                playback.player.play()
            }
            .padding(.bottom, 8)
        }
    }

    private var previewStep: some View {
        VStack(spacing: 12) {
            ZStack {
                PlayerLayerView(player: playback.player)
                OverlayCanvas(scene: draftScene, time: playback.currentTime)
            }
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .onTapGesture { playback.togglePlay() }

            PillButton(title: "Export video") { finish(openStudio: false) }
            PillButton(title: "Fine-tune in Studio", kind: .secondary) { finish(openStudio: true) }
        }
        .padding(.bottom, 8)
    }

    // MARK: Logic

    private var unitLabel: String {
        (context.challenge ?? context.remix?.challenge)?.metric.unitLabel ?? "reps"
    }

    private var label: String { exercise.uppercased() }

    private var draftLayers: [WidgetLayer] {
        if let remix = context.remix {
            return remix.layers.map { layer in
                var copy = layer
                copy.data.repMarks = []
                copy.data.manualValue = result
                copy.data.target = hasTarget ? target : nil
                copy.data.headline = "MY TURN."
                return copy
            }
        }
        return template.layers(result: result, target: hasTarget ? target : nil, label: label, isChallenge: context.challenge != nil)
    }

    private var draftScene: OverlayScene {
        OverlayScene(layers: draftLayers,
                     collection: context.remix?.collection ?? template.collection,
                     accent: context.remix?.accent ?? accent,
                     duration: asset?.duration ?? 0)
    }

    private func previewScene(for item: QuickTemplate) -> OverlayScene {
        OverlayScene(layers: item.layers(result: result, target: hasTarget ? target : nil, label: label, isChallenge: context.challenge != nil),
                     collection: item.collection, accent: accent, duration: 1)
    }

    private func applyContext() {
        if let challenge = context.challenge {
            exercise = challenge.exercise
            template = .challenge
            if let t = context.target { result = t; target = Int(t); hasTarget = true }
        }
        if let remix = context.remix {
            exercise = remix.challenge.exercise
            accent = remix.accent
            if let t = context.target { target = Int(t); hasTarget = true; result = t }
        }
    }

    private func importClip(_ item: PhotosPickerItem?) {
        guard let item else { return }
        isImporting = true
        importError = nil
        Task {
            defer { isImporting = false }
            do {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                    importError = "That item isn't a video."
                    return
                }
                asset = try await store.media.adopt(movie.url)
                try? FileManager.default.removeItem(at: movie.url)
                advanceAfterImport()
            } catch {
                importError = "Couldn't import that clip. \(error.localizedDescription)"
            }
        }
    }

    /// Uses one of the bundled sample clips instead of a video from Photos.
    private func useSample(_ clip: SampleClip) {
        isImporting = true
        importError = nil
        Task {
            defer { isImporting = false }
            do {
                asset = try await store.importSample(clip)
                if context.challenge == nil && context.remix == nil {
                    exercise = clip.title
                    if clip != .deadhang { result = Double(clip.repMarks.count) }
                }
                advanceAfterImport()
            } catch {
                importError = "Couldn't load the sample clip."
            }
        }
    }

    private func advanceAfterImport() {
        if context.remix != nil {
            step = .numbers
        } else if context.challenge != nil {
            step = .template
        } else {
            step = .mode
        }
    }

    private func makeProject() -> Project {
        let challenge = context.challenge ?? context.remix?.challenge
        var project = Project(name: exercise.isEmpty ? "New video" : exercise.capitalized)
        project.media = asset
        project.collection = context.remix?.collection ?? template.collection
        project.accent = context.remix?.accent ?? accent
        project.layers = draftLayers
        if let challenge {
            project.challenge = ChallengeContext(challenge: challenge,
                                                 senderName: context.remix?.senderName,
                                                 senderResult: context.remix?.senderResult,
                                                 myResult: result,
                                                 isResponse: context.remix != nil)
        }
        return project
    }

    private func openStudio() {
        var project = Project(name: "New video")
        project.media = asset
        var counter = WidgetLayer(kind: .repCounter)
        counter.transform.center = NormPoint(x: 0.34, y: 0.70)
        project.layers = [counter]
        store.save(project)
        let id = project.id
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.editingProjectID = id }
    }

    private func finish(openStudio: Bool) {
        playback.pause()
        let project = makeProject()
        store.save(project)
        if let challenge = project.challenge?.challenge {
            store.recordAttempt(challenge: challenge, result: result, projectID: project.id)
        }
        if openStudio {
            let id = project.id
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.editingProjectID = id }
        } else {
            exportProject = project
        }
    }
}
