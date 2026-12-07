import SwiftUI
import AVFoundation

// MARK: - Shared video stage

/// The 9:16 video with the graphic drawn on top, sized to fit.
struct VideoStage: View {
    let playback: PlaybackController
    let look: RepLook
    let result: RepResult
    var showGraphic = true
    var corner: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let size = fit(geo.size)
            ZStack {
                PlayerLayerView(player: playback.player)
                if showGraphic { LookOverlay(look: look, result: result, time: playback.currentTime) }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    func fit(_ s: CGSize) -> CGSize {
        let w = min(s.width, s.height * 9 / 16)
        return CGSize(width: w, height: w * 16 / 9)
    }
}

/// Where a made video lives: next to the clips, one per project.
extension MediaLibrary {
    func madeURL(_ id: UUID) -> URL { url(for: "made-\(id.uuidString).mp4") }
    func hasMade(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: madeURL(id).path) }
}

// MARK: - Studio

struct StudioScreen: View {
    let projectID: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var playback = PlaybackController()

    @State private var look = RepLook()
    @State private var result = RepResult()
    @State private var loaded = false

    enum Detect: Equatable { case idle, running, found(MotionSuggestion), none }
    @State private var detect: Detect = .idle
    @State private var sheet: EditTab?
    @State private var dragStart: CGPoint?
    @State private var scaleStart: Double?
    @State private var snapped = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "Studio", trailing: "Preview", trailingAction: goPreview) { app.pop() }

            GeometryReader { geo in
                let size = stageSize(geo.size)
                ZStack {
                    PlayerLayerView(player: playback.player)
                    LookOverlay(look: look, result: result, time: playback.currentTime)
                    if snapped {
                        Rectangle().fill(Theme.guide).frame(width: 1).frame(maxHeight: .infinity)
                    }
                    graphicHandle(canvas: size)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
                .onTapGesture { playback.togglePlay() }
                .overlay(alignment: .center) {
                    if !playback.isPlaying {
                        Image(systemName: "play.fill").font(.system(size: 26)).foregroundStyle(.white.opacity(0.85))
                            .allowsHitTesting(false)
                    }
                }
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .padding(.horizontal, 16)

            detectionCard
                .padding(.horizontal, 16).padding(.top, 12)

            Timeline(playback: playback, result: result)
                .padding(.horizontal, 16).padding(.top, 12)

            HStack(spacing: 10) {
                OutlineButton(title: "Edit graphic", systemImage: "slider.horizontal.3", height: 52) { sheet = .data }
                CreamButton(title: "Preview →", height: 52, action: goPreview)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        }
        .bareScreen()
        .sheet(item: $sheet) { tab in
            EditGraphicSheet(tab: tab, look: $look, result: $result, duration: playback.duration,
                             recount: { Task { await runDetection() } })
                .presentationDetents([.medium, .large])
        }
        .task { await load() }
        .onChange(of: look) { _, _ in persist() }
        .onChange(of: result) { _, _ in persist() }
        .onDisappear { playback.pause() }
    }

    private func stageSize(_ s: CGSize) -> CGSize {
        let w = min(s.width, s.height * 9 / 16)
        return CGSize(width: w, height: w * 16 / 9)
    }

    /// Drag to move, pinch to resize, snaps to the centre line.
    private func graphicHandle(canvas: CGSize) -> some View {
        let frame = LookRenderer(canvasSize: canvas).frame(look, result)
        return Rectangle()
            .fill(Color.white.opacity(0.001))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(dragStart == nil ? 0 : 0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            .frame(width: frame.width + 24, height: frame.height + 24)
            .position(x: frame.midX, y: frame.midY)
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        if dragStart == nil { dragStart = CGPoint(x: CGFloat(look.x), y: CGFloat(look.y)) }
                        guard let s = dragStart else { return }
                        var nx = Double(s.x + g.translation.width / canvas.width)
                        let ny = Double(s.y + g.translation.height / canvas.height)
                        let w = Double(frame.width / canvas.width)
                        let h = Double(frame.height / canvas.height)
                        let centre: Double = nx + w / 2
                        snapped = Swift.abs(centre - 0.5) < 0.012
                        if snapped { nx = 0.5 - w / 2 }
                        look.x = Swift.min(Swift.max(nx, 0), 1 - w)
                        look.y = Swift.min(Swift.max(ny, 0), 1 - h)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        if snapped { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                        snapped = false
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { m in
                        if scaleStart == nil { scaleStart = look.scale }
                        look.scale = Swift.min(Swift.max((scaleStart ?? 1) * Double(m), 0.5), 2.4)
                    }
                    .onEnded { _ in scaleStart = nil }
            )
            .accessibilityLabel("Graphic. Drag to move, pinch to resize.")
    }

    @ViewBuilder private var detectionCard: some View {
        switch detect {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 10) {
                ProgressView().tint(Theme.text)
                Text(result.unit == .reps ? "Counting your reps…" : "Finding when you start…").font(AppFont.ui(15))
                Spacer()
            }
            .padding(14)
            .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 14))
        case .found(let s):
            VStack(alignment: .leading, spacing: 10) {
                if s.unit == .reps {
                    Text("We counted \(Int(s.value)) reps").font(AppFont.ui(17))
                } else {
                    Text("You kept going for \(Int(s.value)) sec").font(AppFont.ui(17))
                    if let a = s.activeStart, let b = s.activeEnd {
                        Text("\(mmss(a)) → \(mmss(b))").font(AppFont.mono(13)).foregroundStyle(Theme.secondary)
                    }
                }
                HStack(spacing: 8) {
                    Chip(title: "Use", selected: true, small: true) { apply(s) }
                    Chip(title: "Edit", selected: false, small: true) { apply(s); sheet = .data }
                    Chip(title: "Recount", selected: false, small: true) { Task { await runDetection() } }
                    Spacer()
                    Button { detect = .idle } label: { Image(systemName: "xmark").foregroundStyle(Theme.secondary) }.buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 14))
        case .none:
            HStack {
                Text("Couldn't count this one. Set your number in Edit graphic.").font(AppFont.ui(14)).foregroundStyle(Theme.soft)
                Spacer()
                Button { detect = .idle } label: { Image(systemName: "xmark").foregroundStyle(Theme.secondary) }.buttonStyle(.plain)
            }
            .padding(14)
            .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func apply(_ s: MotionSuggestion) {
        result.unit = s.unit
        result.value = s.value
        result.repTimes = s.repTimes
        result.activeStart = s.activeStart
        result.activeEnd = s.activeEnd
        result.confirmed = true
        detect = .idle
    }

    private func load() async {
        guard !loaded, let p = store.project(id: projectID), let url = store.url(for: p) else { return }
        loaded = true
        look = p.look ?? RepLook()
        result = p.result ?? RepResult()
        playback.load(url: url)
        if app.detectOnOpen.contains(projectID) {
            app.detectOnOpen.remove(projectID)
            await runDetection()
        }
    }

    private func runDetection() async {
        guard let p = store.project(id: projectID), let url = store.url(for: p) else { return }
        detect = .running
        let s = await MotionAnalyzer.analyze(url: url, exercise: result.exercise, unit: result.unit)
        if let s, s.value > 0 { detect = .found(s) } else { detect = .none }
    }

    private func persist() {
        guard loaded else { return }
        let l = look, r = result
        store.update(projectID) { $0.look = l; $0.result = r }
        UserDefaults.standard.set(r.exercise, forKey: "rep.lastExercise")
    }

    private func goPreview() {
        playback.pause()
        app.push(.preview(projectID))
    }
}

// MARK: - Timeline

/// Scrubber with rep ticks and the working-time band.
struct Timeline: View {
    let playback: PlaybackController
    let result: RepResult

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let d = max(playback.duration, 0.01)
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.rule).frame(height: 4)
                    if let a = result.activeStart, let b = result.activeEnd, b > a {
                        Capsule().fill(Theme.guide.opacity(0.45))
                            .frame(width: max(2, CGFloat((b - a) / d) * w), height: 4)
                            .offset(x: CGFloat(a / d) * w)
                    }
                    ForEach(Array(result.repTimes.enumerated()), id: \.offset) { _, t in
                        Rectangle().fill(Theme.text.opacity(0.7)).frame(width: 1.5, height: 10)
                            .offset(x: CGFloat(t / d) * w)
                    }
                    Circle().fill(Theme.text).frame(width: 14, height: 14)
                        .offset(x: CGFloat(playback.currentTime / d) * w - 7)
                }
                .frame(height: 20)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    playback.pause()
                    playback.seek(to: Double(min(max(g.location.x / w, 0), 1)) * d)
                })
            }
            .frame(height: 20)
            HStack {
                Text(mmss(playback.currentTime))
                Spacer()
                Text(mmss(playback.duration))
            }
            .font(AppFont.mono(12)).foregroundStyle(Theme.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue("\(mmss(playback.currentTime)) of \(mmss(playback.duration))")
    }
}

// MARK: - Edit graphic sheet

enum EditTab: String, Identifiable, CaseIterable {
    case data = "Data", style = "Style", timing = "Timing"
    var id: String { rawValue }
}

struct EditGraphicSheet: View {
    @State var tab: EditTab
    @Binding var look: RepLook
    @Binding var result: RepResult
    let duration: Double
    let recount: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var customExercise = ""

    var body: some View {
        SheetChrome {
            HStack {
                TextTabs(items: EditTab.allCases.map(\.rawValue), selection: Binding(get: { tab.rawValue }, set: { tab = EditTab(rawValue: $0) ?? .data }), size: 20)
                Spacer()
                Button("Done") { dismiss() }.font(AppFont.ui(16)).foregroundStyle(Theme.text).buttonStyle(.plain)
            }
            .padding(.bottom, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch tab {
                    case .data: dataTab
                    case .style: styleTab
                    case .timing: timingTab
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var dataTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            group("Exercise") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ChallengeItem.exercises, id: \.self) { e in
                            Chip(title: e, selected: result.exercise == e, small: true) {
                                result.exercise = e
                                result.unit = ChallengeItem.defaultUnit(for: e)
                            }
                        }
                    }
                }
                TextField("", text: $customExercise, prompt: Text("Or type your own").foregroundStyle(Theme.secondary))
                    .font(AppFont.ui(16))
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rule() }
                    .onSubmit { let t = customExercise.trimmingCharacters(in: .whitespaces); if !t.isEmpty { result.exercise = String(t.prefix(24)) } }
            }
            group("Your number") {
                HStack(spacing: 18) {
                    stepButton("minus") { result.value = max(0, result.value - result.unit.step); result.repTimes = [] }
                    Text(result.valueText).font(AppFont.mono(40, light: true)).frame(minWidth: 90)
                    stepButton("plus") { result.value += result.unit.step; result.repTimes = [] }
                    Spacer()
                }
                HStack(spacing: 8) {
                    ForEach(LookUnit.allCases) { u in
                        Chip(title: u.short, selected: result.unit == u, small: true) { result.unit = u }
                    }
                }
            }
            group("Label") {
                HStack(spacing: 8) {
                    ForEach(LabelMode.allCases) { m in
                        Chip(title: m.title, selected: look.labelMode == m, small: true) { look.labelMode = m }
                    }
                }
                if look.labelMode == .custom {
                    TextField("", text: $look.customLabel, prompt: Text("Up to 24 characters").foregroundStyle(Theme.secondary))
                        .font(AppFont.ui(16))
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rule() }
                        .onChange(of: look.customLabel) { _, v in if v.count > 24 { look.customLabel = String(v.prefix(24)) } }
                }
            }
            Button { recount(); dismiss() } label: {
                Label(result.unit == .reps ? "Count my reps again" : "Find my working time again", systemImage: "sparkles")
                    .font(AppFont.ui(15)).foregroundStyle(Theme.soft)
            }
            .buttonStyle(.plain)
        }
    }

    private var styleTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            group("Style") {
                HStack(spacing: 8) {
                    ForEach(availableStyles) { s in
                        Chip(title: s.title, selected: look.style == s, small: true) { look.style = s }
                    }
                }
            }
            group("Colour") {
                HStack(spacing: 14) {
                    ForEach(RepLook.palette, id: \.name) { item in
                        Button { look.color = item.color } label: {
                            Circle().fill(Color(item.color)).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Theme.text, lineWidth: look.color == item.color ? 2 : 0).padding(-4))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                    }
                }
                .padding(.leading, 4)
            }
            group("Size") {
                Slider(value: $look.scale, in: 0.5...2.4)
            }
            Button("Centre it") { look.x = 0.5 - 0.15 * look.scale }
                .font(AppFont.ui(15)).foregroundStyle(Theme.soft).buttonStyle(.plain)
        }
    }

    private var availableStyles: [LookStyle] {
        result.senderValue != nil ? LookStyle.allCases : [.quiet, .ring]
    }

    private var timingTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            if result.unit == .sec {
                let d = max(duration, 1)
                group("Starts at \(mmss(result.activeStart ?? 0))") {
                    Slider(value: Binding(get: { result.activeStart ?? 0 }, set: { result.activeStart = min($0, (result.activeEnd ?? d) - 0.5) }), in: 0...d)
                }
                group("Ends at \(mmss(result.activeEnd ?? d))") {
                    Slider(value: Binding(get: { result.activeEnd ?? d }, set: { result.activeEnd = max($0, (result.activeStart ?? 0) + 0.5) }), in: 0...d)
                }
                Text("The clock counts down from your number once you start.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
            } else if result.unit == .reps {
                group(result.repTimes.isEmpty ? "No rep marks" : "\(result.repTimes.count) rep marks") {
                    Text(result.repTimes.isEmpty
                         ? "The number stays still. Count your reps to make it tick up with each one."
                         : "The number ticks up at each mark on the timeline.")
                        .font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                    if !result.repTimes.isEmpty {
                        Button("Clear marks") { result.repTimes = [] }.font(AppFont.ui(15)).foregroundStyle(Theme.soft).buttonStyle(.plain)
                    }
                }
            } else {
                Text("Weight stays on screen for the whole video.").font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
            content()
        }
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.text)
                .frame(width: 44, height: 44).overlay(Circle().stroke(Theme.outline))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Preview

struct PreviewScreen: View {
    let projectID: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var playback = PlaybackController()
    @State private var look = RepLook()
    @State private var result = RepResult()
    @State private var muted = false
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: result.exercise, trailing: "Edit", trailingAction: { app.pop() }) { app.pop() }

            VideoStage(playback: playback, look: look, result: result)
                .padding(.horizontal, 16)
                .onTapGesture { playback.togglePlay() }

            HStack(spacing: 8) {
                ForEach(result.senderValue != nil ? LookStyle.allCases : [.quiet, .ring]) { s in
                    Chip(title: s.title, selected: look.style == s, small: true) { look.style = s }
                }
                Spacer()
                Button { muted.toggle(); playback.player.isMuted = muted } label: {
                    Image(systemName: muted ? "speaker.slash" : "speaker.wave.2")
                        .font(.system(size: 17, weight: .light)).foregroundStyle(Theme.text)
                        .frame(width: 40, height: 34).overlay(Capsule().stroke(Theme.outline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(muted ? "Sound off" : "Sound on")
            }
            .padding(.horizontal, 16).padding(.top, 14)

            HStack {
                Text(result.exercise).font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                Spacer()
                Button { result.value = max(0, result.value - result.unit.step); result.repTimes = [] } label: { Image(systemName: "minus") }
                Text(result.summary).font(AppFont.mono(17)).frame(minWidth: 80)
                Button { result.value += result.unit.step; result.repTimes = [] } label: { Image(systemName: "plus") }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16).padding(.top, 12)

            CreamButton(title: "Make video →") {
                playback.pause()
                save()
                app.push(.making(projectID))
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        }
        .bareScreen()
        .task {
            guard !loaded, let p = store.project(id: projectID), let url = store.url(for: p) else { return }
            loaded = true
            look = p.look ?? RepLook()
            result = p.result ?? RepResult()
            muted = !(p.media?.audioEnabled ?? true)
            playback.load(url: url)
            playback.player.isMuted = muted
            playback.togglePlay()
        }
        .onChange(of: look) { _, _ in save() }
        .onChange(of: result) { _, _ in save() }
        .onDisappear { playback.pause() }
    }

    private func save() {
        guard loaded else { return }
        let l = look, r = result, m = muted
        store.update(projectID) { $0.look = l; $0.result = r; $0.media?.audioEnabled = !m }
    }
}

// MARK: - Making

struct MakingScreen: View {
    let projectID: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var exporter = ExportService()
    @State private var failed: String?
    @State private var progress: Double = 0

    var body: some View {
        VStack(spacing: 24) {
            TopBar(showsBack: true) { exporter.cancel(); app.pop() }
            Spacer()
            ZStack {
                Circle().stroke(Theme.rule, lineWidth: 3)
                Circle().trim(from: 0, to: progress).stroke(Theme.cream, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(Int(progress * 100))%").font(AppFont.mono(34, light: true))
            }
            .frame(width: 168, height: 168)
            .animation(.linear(duration: 0.15), value: progress)
            Text(failed == nil ? "Making your video" : "That didn't work").font(AppFont.ui(24, .light))
            Text(failed ?? "Keep REP open. It's all done on your phone.").font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center).padding(.horizontal, 30)
            Spacer()
            if failed != nil {
                CreamButton(title: "Try again") { Task { await make() } }.padding(.horizontal, 16)
            } else {
                Button("Cancel") { exporter.cancel(); app.pop() }.font(AppFont.ui(16)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        }
        .padding(.bottom, 12)
        .bareScreen()
        .task { await make() }
        // Locking the phone stops the export, so keep the screen on while it runs.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: exporter.state) { _, s in if case .exporting(let p) = s { progress = p } }
    }

    private func make() async {
        failed = nil
        progress = 0
        guard let p = store.project(id: projectID) else { return }
        await exporter.export(p, media: store.media)
        switch exporter.state {
        case .finished(let url):
            let dest = store.media.madeURL(projectID)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: url, to: dest)
            } catch {
                failed = "Couldn't keep the video. Free up some space and try again."
                return
            }
            store.update(projectID) { $0.publishedAt = Date() }
            if let r = p.result, let id = r.challengeID, let item = ChallengeItem.find(id) {
                store.recordAttempt(challenge: item.linkChallenge, result: r.value, projectID: projectID)
            }
            progress = 1
            app.replaceTop(with: .ready(projectID))
        case .failed(let message):
            failed = message
        default:
            break
        }
    }
}

// MARK: - Ready

struct ReadyScreen: View {
    let projectID: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session
    @Environment(TemplateShelf.self) private var shelf
    @State private var naming = false
    @State private var templateName = ""
    @State private var saving = false

    private var project: Project? { store.project(id: projectID) }
    private var madeURL: URL { store.media.madeURL(projectID) }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(trailing: "Done", trailingAction: { app.popToRoot() }) { app.popToRoot() }

            LoopingVideo(url: store.media.hasMade(projectID) ? madeURL : project.flatMap { store.url(for: $0) }, gravity: .resizeAspect)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 40)

            Text("Your video is ready").font(AppFont.ui(28, .light)).padding(.top, 18)
            if let r = project?.result {
                Text("\(r.exercise) · \(r.summary)").font(AppFont.ui(15)).foregroundStyle(Theme.secondary).padding(.top, 4)
            }

            VStack(spacing: 10) {
                CreamButton(title: saving ? "Saving…" : "Save video", systemImage: "arrow.down.to.line") { Task { await saveVideo() } }
                HStack(spacing: 10) {
                    ShareLink(item: madeURL) {
                        Text("Share").font(AppFont.ui(17)).foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 52).overlay(Capsule().stroke(Theme.text))
                    }
                    if let link = challengeLink {
                        ShareLink(item: link, message: Text(challengeMessage)) {
                            Text("Challenge a friend").font(AppFont.ui(17)).foregroundStyle(Theme.text)
                                .frame(maxWidth: .infinity, minHeight: 52).overlay(Capsule().stroke(Theme.text))
                        }
                    }
                }
                Button("Save as template") {
                    templateName = "\(project?.result?.exercise ?? "My") · \(project?.look?.style.title ?? "Quiet")"
                    naming = true
                }
                .font(AppFont.ui(16)).foregroundStyle(Theme.soft).buttonStyle(.plain).padding(.top, 6)
            }
            .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 10)
        }
        .bareScreen()
        .alert("Save as template", isPresented: $naming) {
            TextField("Name", text: $templateName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let look = project?.look {
                    shelf.save(name: String(templateName.prefix(40)), look: look)
                    app.say("Template saved")
                }
            }
        } message: {
            Text("Keeps the style, colour, size and position.")
        }
    }

    private var challengeLink: URL? {
        guard let p = project, let r = p.result else { return nil }
        let item = r.challengeID.flatMap(ChallengeItem.find) ?? ChallengeItem.forExercise(r.exercise)
        let challenge = item?.linkChallenge ?? Challenge(id: "custom", title: r.exercise, exercise: r.exercise, category: .strength,
                                                        metric: r.unit == .reps ? .reps : (r.unit == .sec ? .duration : .weight),
                                                        rules: ["Results are self-reported."], suggestedTarget: r.value)
        let payload = ChallengePayload(challenge: challenge, senderName: session.name.isEmpty ? nil : session.name,
                                       senderResult: r.value, collection: .editorial, accent: p.look?.color ?? .lime,
                                       layers: [], createdAt: Date())
        return try? ChallengeLinkCodec.url(for: payload)
    }

    private var challengeMessage: String {
        guard let r = project?.result else { return "Your turn." }
        return "I did \(r.summary) of \(r.exercise.lowercased()). Your turn."
    }

    private func saveVideo() async {
        saving = true
        defer { saving = false }
        do {
            try await ExportService.saveToPhotos(madeURL)
            app.say("Saved to Photos")
        } catch {
            app.say(error.localizedDescription)
        }
    }
}
