import SwiftUI

/// The one screen after import: the clip playing with one overlay, the
/// exercise, a single result, a Style control and Share. Studio lives in the
/// overflow menu and opens this same draft.
struct QuickPreviewView: View {
    let projectID: UUID

    @Environment(ProjectStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var project: Project?
    @State private var info = QuickDraftInfo()
    @State private var resultText = ""
    @State private var playback = PlaybackController()
    @State private var showStudio = false
    @State private var showExport = false
    @FocusState private var focus: Field?

    enum Field { case exercise, result }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if let project {
                content(project)
            } else {
                ProgressView().tint(Theme.lime)
            }
        }
        .onAppear(perform: load)
        .onDisappear { playback.teardown() }
        .fullScreenCover(isPresented: $showStudio, onDismiss: returnFromStudio) {
            if let project { EditorView(project: project, store: store) }
        }
        .fullScreenCover(isPresented: $showExport) {
            if let project {
                ShareExportView(project: project) { finished in
                    showExport = false
                    if finished { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { dismiss() } }
                }
            }
        }
    }

    // MARK: Layout

    private func content(_ project: Project) -> some View {
        VStack(spacing: 14) {
            topBar
            videoArea(project)
                .layoutPriority(1)
            controls(project)
            PillButton(title: "Share", systemImage: "square.and.arrow.up") { share() }
                .disabled(project.media == nil)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }.foregroundStyle(Theme.lime)
            }
        }
    }

    private var topBar: some View {
        HStack {
            IconCircleButton(systemImage: "xmark", accessibilityLabel: "Close. Your draft is kept.") { close() }
            Spacer()
            Text(info.sample != nil ? "Sample clip" : "Your video").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Menu {
                Button("Open in Studio", systemImage: "slider.horizontal.3") { openStudio() }
                if let media = project?.media {
                    Button(media.audioEnabled ? "Mute original audio" : "Use original audio",
                           systemImage: media.audioEnabled ? "speaker.slash" : "speaker.wave.2") { toggleAudio() }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(Theme.card, in: Circle())
            }
            .accessibilityLabel("More")
        }
    }

    private func videoArea(_ project: Project) -> some View {
        ZStack {
            PlayerLayerView(player: playback.player)
            OverlayCanvas(scene: OverlayScene(project: project), time: playback.currentTime)
            if !playback.isPlaying {
                Image(systemName: "play.fill").font(.system(size: 26)).foregroundStyle(.white)
                    .frame(width: 64, height: 64).background(.black.opacity(0.45), in: Circle())
                    .allowsHitTesting(false)
            }
        }
        .aspectRatio(9.0 / 16.0, contentMode: .fit)
        .background(Theme.frame)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .contentShape(Rectangle())
        .onTapGesture { focus = nil; playback.togglePlay() }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
        .frame(maxWidth: .infinity)
    }

    private func controls(_ project: Project) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Exercise", text: $info.exercise)
                    .focused($focus, equals: .exercise)
                    .font(AppFont.label(16))
                    .submitLabel(.next)
                    .onSubmit { focus = .result }
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                    .onChange(of: info.exercise) { _, _ in commit() }

                if QuickDraft.countIsFromMarks(project) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(countFromMarks(project)).font(AppFont.number(20))
                        Text("from Studio marks").font(AppFont.caption(11)).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 14).frame(width: 132, height: 52, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                } else {
                    resultField
                }
            }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Text("Style").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary).padding(.trailing, 2)
                    ForEach(QuickDraft.styles) { style in
                        Chip(title: style.title, isSelected: info.style == style) {
                            info.style = style
                            commit()
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var resultField: some View {
        HStack(spacing: 4) {
            TextField("Result", text: $resultText)
                .focused($focus, equals: .result)
                .keyboardType(.decimalPad)
                .font(AppFont.number(20))
                .multilineTextAlignment(.trailing)
                .onChange(of: resultText) { _, text in
                    info.result = Double(text.replacingOccurrences(of: ",", with: "."))
                    commit()
                }
            Menu {
                Picker("Unit", selection: $info.unit) {
                    ForEach(ResultUnit.allCases) { Text($0.fieldLabel).tag($0) }
                }
            } label: {
                HStack(spacing: 2) {
                    Text(info.unit.fieldLabel).font(AppFont.label(15))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(Theme.lime)
            }
            .onChange(of: info.unit) { _, _ in commit() }
            .accessibilityLabel("Unit, \(info.unit.fieldLabel)")
        }
        .padding(.horizontal, 14).frame(width: 132, height: 52)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func countFromMarks(_ project: Project) -> String {
        guard let i = QuickDraft.primaryIndex(in: project) else { return "" }
        return "\(project.layers[i].data.repMarks.count) reps"
    }

    // MARK: Actions

    private func load() {
        guard project == nil, let stored = store.project(id: projectID) else { return }
        project = stored
        info = stored.quick ?? QuickDraftInfo()
        resultText = info.result.map(WidgetEvaluator.number) ?? ""
        if let media = stored.media {
            playback.load(url: store.media.url(for: media.fileName))
            playback.player.isMuted = !media.audioEnabled
            playback.player.play()
        }
        // Lets automated screenshots run the share path.
        if UserDefaults.standard.string(forKey: "REPScreen") == "share-sample" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { share() }
        }
    }

    /// Writes the preview's values into the draft and saves it.
    private func commit() {
        guard var updated = project else { return }
        QuickDraft.apply(info, to: &updated)
        info = updated.quick ?? info
        project = updated
        store.save(updated)
    }

    private func toggleAudio() {
        guard var updated = project, var media = updated.media else { return }
        media.audioEnabled.toggle()
        updated.media = media
        project = updated
        store.save(updated)
        playback.player.isMuted = !media.audioEnabled
    }

    private func openStudio() {
        focus = nil
        playback.pause()
        info.studioOpened = true
        commit()
        showStudio = true
    }

    /// Picks up whatever Studio saved. Nothing is regenerated.
    private func returnFromStudio() {
        guard let stored = store.project(id: projectID) else { return }
        var updated = stored
        var quick = stored.quick ?? info
        quick.studioOpened = true
        if let style = QuickDraft.styles.first(where: { $0.collection == stored.collection }) { quick.style = style }
        updated.quick = quick
        project = updated
        info = quick
        store.save(updated)
    }

    private func share() {
        focus = nil
        playback.pause()
        commit()
        showExport = true
    }

    private func close() {
        focus = nil
        commit()
        dismiss()
    }
}
