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

/// Three short steps over the video: what you did, your number, the look.
struct StudioScreen: View {
    let projectID: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var playback = PlaybackController()

    @State private var look = RepLook()
    @State private var result = RepResult()
    @State private var loaded = false
    @State private var step = 1

    enum Detect: Equatable { case idle, running, found, none }
    @State private var detect: Detect = .idle
    @State private var suggestion: MotionSuggestion?
    /// What the last count was for, so changing the exercise counts again.
    @State private var countedFor = ""

    @State private var dragStart: CGPoint?
    @State private var scaleStart: Double?
    @State private var snapped = false
    @State private var customExercise = ""
    @FocusState private var typing: Bool
    @State private var tapping = false
    @State private var marks: [Double] = []
    @State private var muted = false
    @State private var lookTab = "Style"

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "Step \(step) of 3") { goBack() }

            GeometryReader { geo in
                let size = stageSize(geo.size)
                ZStack {
                    PlayerLayerView(player: playback.player)
                    LookOverlay(look: look, result: result, time: playback.currentTime)
                    if snapped {
                        Rectangle().fill(Theme.guide).frame(width: 1).frame(maxHeight: .infinity)
                    }
                    if step == 3 { graphicHandle(canvas: size) }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
                .onTapGesture { typing = false; if !tapping { playback.togglePlay() } }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { m in
                            guard step == 3 else { return }
                            if scaleStart == nil { scaleStart = look.scale }
                            look.scale = Swift.min(Swift.max((scaleStart ?? 1) * Double(m), 0.5), 2.4)
                        }
                        .onEnded { _ in scaleStart = nil }
                )
                .overlay {
                    if !playback.isPlaying {
                        Image(systemName: "play.fill").font(.system(size: 24)).foregroundStyle(.white.opacity(0.85))
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .topTrailing) { soundButton }
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .padding(.horizontal, 12)

            Timeline(playback: playback, result: result)
                .padding(.horizontal, 24).padding(.top, 10)

            // Same height on every step, so the video never resizes or jumps.
            VStack(spacing: 10) {
                ScrollView {
                    panel.frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                if !tapping { primaryButton }
            }
            .frame(height: 312)
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        }
        .bareScreen()
        .task { await load() }
        .onChange(of: look) { _, _ in persist() }
        .onChange(of: result) { _, _ in persist() }
        .onDisappear { playback.pause() }
    }

    // MARK: Panels

    @ViewBuilder private var panel: some View {
        if tapping { tapAlongPanel } else { stepPanel }
    }

    @ViewBuilder private var stepPanel: some View {
        switch step {
        case 1: exerciseStep
        case 2: numberStep
        default: lookStep
        }
    }

    private var exerciseStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What are you doing?").font(AppFont.ui(24, .light))
            FlowLayout(spacing: 8) {
                ForEach(ChallengeItem.exercises, id: \.self) { e in
                    Chip(title: e, selected: result.exercise == e, small: true) { pick(e) }
                }
            }
            TextField("", text: $customExercise, prompt: Text("Something else? Type it").foregroundStyle(Theme.secondary))
                .font(AppFont.ui(17))
                .focused($typing)
                .submitLabel(.done)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rule() }
                .onSubmit { useCustomExercise() }
        }
    }

    private var numberStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.unit == .reps ? "Your set" : "Your number").font(AppFont.ui(24, .light))
                Spacer()
                TextTabs(items: ["Reps", "Time", "Weight"], selection: Binding(
                    get: { result.unit == .reps ? "Reps" : (result.unit == .sec ? "Time" : "Weight") },
                    set: { setKind($0) }), size: 16)
            }

            if result.unit == .reps {
                repsEditor
            } else {
                HStack(spacing: 18) {
                    stepButton("minus") { bump(-1) }
                    Text(result.valueText).font(AppFont.mono(40, light: true)).frame(minWidth: 96)
                        .contentTransition(.numericText())
                    stepButton("plus") { bump(1) }
                    Spacer()
                    if result.unit == .kg || result.unit == .lb {
                        unitPicker(selection: Binding(get: { result.unit }, set: { result.unit = $0 }))
                    } else {
                        Text(result.unit.short).font(AppFont.ui(17)).foregroundStyle(Theme.secondary)
                    }
                }
                if result.unit == .sec {
                    TimeRangeBar(result: $result, playback: playback)
                    timingRow
                }
            }

            countLine
        }
    }

    /// Reps: the count, the pace and the set time, with two ways to fix
    /// the count: − / + for one or two, or tap along to recount it all.
    private var repsEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                stepButton("minus") { removeRep() }
                VStack(spacing: 0) {
                    Text(result.valueText).font(AppFont.mono(40, light: true))
                        .contentTransition(.numericText())
                    Text("REPS").font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
                }
                .frame(minWidth: 72)
                stepButton("plus") { addRep() }
                Spacer()
                Button { startTapping() } label: {
                    Label("Tap along", systemImage: "hand.tap")
                        .font(AppFont.ui(15)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 14).frame(height: 40)
                        .overlay(Capsule().stroke(Theme.outline))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Play the video and tap each rep to recount")
            }
            .accessibilityElement(children: .contain)

            weightRow
        }
    }

    /// Detection status, or how to set the number by hand.
    @ViewBuilder private var countLine: some View {
        switch detect {
        case .running:
            HStack(spacing: 8) {
                ProgressView().tint(Theme.text).scaleEffect(0.8)
                Text(result.unit == .reps ? "Counting your reps…" : "Finding when you start and stop…")
                    .font(AppFont.ui(15)).foregroundStyle(Theme.soft)
            }
        case .found:
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(Theme.guide)
                Text(foundText).font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Count again") { Task { await runDetection(force: true) } }
                    .font(AppFont.ui(14)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        case .none:
            HStack {
                Text("Couldn't count this clip. Set it by hand.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Try again") { Task { await runDetection(force: true) } }
                    .font(AppFont.ui(14)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        case .idle:
            EmptyView()
        }
    }

    private var foundText: String {
        guard let s = suggestion else { return "" }
        if s.unit == .reps { return "Counted for you. Ticks mark each rep." }
        if let a = s.activeStart, let b = s.activeEnd {
            let what = MotionAnalyzer.holdShape(for: result.exercise) != nil ? "held" : "of work"
            return "\(Int(s.value)) sec \(what), \(mmss(a)) → \(mmss(b))"
        }
        return "\(Int(s.value)) sec of work"
    }

    /// The mark nearest the playhead, if it's close enough to act on.
    private var markAtPlayhead: Double? {
        result.repTimes.min { abs($0 - playback.currentTime) < abs($1 - playback.currentTime) }
            .flatMap { abs($0 - playback.currentTime) < 0.35 ? $0 : nil }
    }

    /// + adds one rep in step with the set (where one was most likely
    /// missed), so the count, the ticks and the pace stay in agreement.
    private func addRep() {
        if !result.repTimes.isEmpty && Int(result.value) == result.repTimes.count {
            result.repTimes = RepMarks.adding(to: result.repTimes, duration: playback.duration)
            result.value = Double(result.repTimes.count)
        } else {
            result.value += 1
        }
        result.confirmed = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// − removes the rep under the playhead if you've stopped on one,
    /// otherwise the last one (usually a stray at the end of the clip).
    private func removeRep() {
        guard result.value > 0 else { return }
        if !result.repTimes.isEmpty && Int(result.value) == result.repTimes.count {
            let m = markAtPlayhead ?? result.repTimes.last!
            result.repTimes.removeAll { $0 == m }
            result.value = Double(result.repTimes.count)
        } else {
            result.value -= 1
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private var weightRow: some View {
        HStack(spacing: 10) {
            if let load = result.load {
                Text("With").font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
                Button { result.load = max(0, load - (result.loadUnit == .kg ? 2.5 : 5)) } label: { Image(systemName: "minus") }
                Text(LookEvaluator.format(load, unit: .kg)).font(AppFont.mono(20)).frame(minWidth: 52)
                Button { result.load = load + (result.loadUnit == .kg ? 2.5 : 5) } label: { Image(systemName: "plus") }
                unitPicker(selection: Binding(get: { result.loadUnit ?? .lb }, set: { result.loadUnit = $0 }))
                Spacer()
                Button { result.load = nil } label: { Image(systemName: "xmark").foregroundStyle(Theme.secondary) }
                    .accessibilityLabel("Remove weight")
            } else {
                Button { result.load = 35; result.loadUnit = result.loadUnit ?? (UserDefaults.standard.string(forKey: "rep.pref.weightUnit") == "kg" ? .kg : .lb) } label: {
                    Label("Add weight", systemImage: "plus").font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
    }

    /// Start, end and clock direction on one row. Scrub, then tap Start or End.
    private var timingRow: some View {
        HStack(spacing: 8) {
            Text("The clock").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
            Spacer(minLength: 0)
            TextTabs(items: ["Counts up", "Counts down"], selection: Binding(
                get: { result.countUp == true ? "Counts up" : "Counts down" },
                set: { result.countUp = $0 == "Counts up" ? true : nil }), size: 14)
        }
    }

    // MARK: Tap along

    private func startTapping() {
        typing = false
        marks = []
        playback.seek(to: max(0, (result.activeStart ?? 0) - 0.5))
        tapping = true
        if !playback.isPlaying { playback.togglePlay() }
    }

    private var tapAlongPanel: some View {
        VStack(spacing: 14) {
            Text("Tap each time you finish a rep").font(AppFont.ui(17)).foregroundStyle(Theme.soft)
            Button {
                marks.append(playback.currentTime)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } label: {
                VStack(spacing: 2) {
                    Text("\(marks.count)").font(AppFont.mono(48, light: true)).contentTransition(.numericText())
                    Text("REPS").font(AppFont.ui(12))
                }
                .foregroundStyle(Theme.ink)
                .frame(width: 150, height: 150)
                .background(Theme.cream, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Rep. \(marks.count) so far")
            HStack(spacing: 10) {
                OutlineButton(title: "Cancel", height: 48) { tapping = false; playback.pause() }
                CreamButton(title: "Done", height: 48) {
                    playback.pause()
                    if !marks.isEmpty {
                        result.repTimes = marks.sorted()
                        result.value = Double(marks.count)
                        result.confirmed = true
                        detect = .idle
                    }
                    tapping = false
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The look, one choice at a time: pick a tab, then a row of options.
    private var lookStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Make it yours").font(AppFont.ui(24, .light))
                Spacer()
                Text("Drag or pinch it").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
            }
            TextTabs(items: ["Style", "Colour", "Label", "Behind"], selection: $lookTab, size: 16)
            Group {
                switch lookTab {
                case "Colour": colourRow
                case "Label": labelRow
                case "Behind": behindRow
                default: styleRow
                }
            }
            .frame(minHeight: 44, alignment: .leading)
        }
    }

    /// One button in the same place on every step.
    private var primaryButton: some View {
        CreamButton(title: step == 3 ? "Preview →" : "Next", height: 52) {
            switch step {
            case 1: useCustomExercise(); goTo(2)
            case 2: goTo(3)
            default:
                typing = false
                playback.pause()
                persistSound()
                app.push(.preview(projectID))
            }
        }
    }

    private var styleRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LookStyle.available(forChallenge: result.senderValue != nil)) { s in
                        let locked = s.isPro && !Pro.shared.unlocked
                        Chip(title: s.title, selected: look.style == s, small: true, locked: locked) {
                            if locked { app.offerPro(.styles) } else { look.style = s }
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                Image(systemName: "textformat.size.smaller").foregroundStyle(Theme.secondary)
                Slider(value: $look.scale, in: 0.5...2.4)
                Image(systemName: "textformat.size.larger").foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Size")
        }
    }

    private var colourRow: some View {
        HStack(spacing: 16) {
            ForEach(RepLook.palette, id: \.name) { item in
                Button { look.color = item.color } label: {
                    Circle().fill(Color(item.color)).frame(width: 30, height: 30)
                        .overlay(Circle().stroke(Theme.outline, lineWidth: 1))
                        .overlay(Circle().stroke(Theme.text, lineWidth: look.color == item.color ? 2 : 0).padding(-4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(look.color == item.color ? .isSelected : [])
            }
        }
        .padding(.leading, 4)
    }

    private var labelRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(LabelMode.allCases) { m in
                    Chip(title: m.title, selected: look.labelMode == m, small: true) {
                        look.labelMode = m
                        typing = m == .custom
                    }
                }
            }
            if look.labelMode == .custom {
                TextField("", text: $look.customLabel, prompt: Text("Your label, up to 24 characters").foregroundStyle(Theme.secondary))
                    .font(AppFont.ui(17))
                    .focused($typing)
                    .submitLabel(.done)
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rule() }
                    .onChange(of: look.customLabel) { _, v in if v.count > 24 { look.customLabel = String(v.prefix(24)) } }
            }
        }
    }

    private var behindRow: some View {
        HStack(spacing: 8) {
            ForEach(RepLook.Backdrop.allCases) { b in
                Chip(title: b.title, selected: look.backdrop == b, small: true) { look.backdrop = b }
            }
        }
    }

    /// Sound on or off, right on the video, from the first step.
    private var soundButton: some View {
        Button {
            muted.toggle()
            playback.player.isMuted = muted
            persistSound()
        } label: {
            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 14)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.45), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(6)
        .accessibilityLabel(muted ? "Sound off" : "Sound on")
    }

    private func persistSound() {
        guard loaded else { return }
        let m = muted
        store.update(projectID) { $0.media?.audioEnabled = !m }
    }

    // MARK: Pieces

    private func unitPicker(selection: Binding<LookUnit>) -> some View {
        HStack(spacing: 6) {
            ForEach([LookUnit.kg, .lb]) { u in
                Chip(title: u.short, selected: selection.wrappedValue == u, small: true) { selection.wrappedValue = u }
            }
        }
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.text)
                .frame(width: 44, height: 44).overlay(Circle().stroke(Theme.outline))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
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
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(dragStart == nil ? 0.25 : 0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            .frame(width: frame.width + 20, height: frame.height + 20)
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
            .accessibilityLabel("Graphic. Drag to move, pinch to resize.")
    }

    // MARK: Actions

    private func pick(_ exercise: String) {
        result.exercise = exercise
        customExercise = ""
        let unit = ChallengeItem.defaultUnit(for: exercise)
        if unit != result.unit { result.unit = unit; result.repTimes = []; result.activeStart = nil; result.activeEnd = nil }
        result.countUp = MotionAnalyzer.holdShape(for: exercise) != nil ? true : nil
    }

    private func useCustomExercise() {
        let t = customExercise.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { result.exercise = String(t.prefix(24)); result.unit = result.unit == .sec ? .sec : .reps }
        typing = false
    }

    private func setKind(_ kind: String) {
        let unit: LookUnit = kind == "Reps" ? .reps : (kind == "Time" ? .sec : (result.loadUnit ?? .lb))
        guard unit != result.unit else { return }
        result.unit = unit
        result.repTimes = []
        if unit != .sec { result.activeStart = nil; result.activeEnd = nil } else { result.fitTimed(duration: playback.duration) }
        if unit == .kg || unit == .lb { detect = .idle; if result.value < 5 { result.value = 35 } }
        else { Task { await runDetection(force: true) } }
    }

    private func bump(_ dir: Double) {
        let stepSize = result.unit == .kg ? 2.5 : (result.unit == .lb ? 5 : 1)
        result.value = max(0, result.value + dir * stepSize)
        // Timed: the end moves with the number, so the clock runs at real speed.
        if result.unit == .sec { result.fitTimed(duration: playback.duration) }
        // Rep marks stay: the graphic still counts up and ends on this number.
    }

    private func goTo(_ s: Int) {
        typing = false
        step = s
        if s == 2 { Task { await runDetection(force: false) } }
    }

    private func goBack() {
        typing = false
        if step > 1 && !(step == 2 && result.challengeID != nil) { step -= 1 } else { app.pop() }
    }

    private func load() async {
        guard !loaded, let p = store.project(id: projectID), let url = store.url(for: p) else { return }
        loaded = true
        look = p.look ?? RepLook()
        result = p.result ?? RepResult()
        muted = !(p.media?.audioEnabled ?? true)
        playback.load(url: url)
        playback.player.isMuted = muted
        // Older timed projects: make the number and the window agree.
        if result.unit == .sec, result.activeStart != nil, let d = p.media?.duration { result.fitTimed(duration: d) }
        // Challenge attempts already know the exercise.
        if result.challengeID != nil { step = 2 }
        if let st = app.studioStartStep { step = st; app.studioStartStep = nil }
        if app.detectOnOpen.contains(projectID) {
            app.detectOnOpen.remove(projectID)
            if step == 2 { await runDetection(force: true) }
        } else {
            countedFor = key
        }
    }

    private var key: String { result.exercise + "|" + result.unit.rawValue }

    /// Counts once per exercise and kind, unless asked again.
    private func runDetection(force: Bool) async {
        guard result.unit == .reps || result.unit == .sec else { detect = .idle; return }
        if !force, UserDefaults.standard.object(forKey: "rep.pref.autoCount") as? Bool == false { return }
        if !force && countedFor == key { return }
        guard let p = store.project(id: projectID), let url = store.url(for: p) else { return }
        countedFor = key
        detect = .running
        let s = await MotionAnalyzer.analyze(url: url, exercise: result.exercise, unit: result.unit)
        guard countedFor == key else { return }   // the person changed something meanwhile
        if let s, s.value > 0 {
            suggestion = s
            result.unit = s.unit
            result.value = s.value
            result.repTimes = s.repTimes
            result.activeStart = s.activeStart
            result.activeEnd = s.activeEnd
            if s.unit == .sec, let a = s.activeStart, let b = s.activeEnd {
                result.setTimedWindow(start: a, end: b, duration: playback.duration)
            }
            if s.unit == .sec && MotionAnalyzer.holdShape(for: result.exercise) != nil { result.countUp = true }
            result.confirmed = true
            detect = .found
        } else {
            detect = .none
            // Don't leave a made-up number on the video.
            if result.unit == .reps && !result.confirmed { result.value = 0; result.repTimes = [] }
        }
    }

    private func persist() {
        guard loaded else { return }
        let l = look, r = result
        store.update(projectID) { $0.look = l; $0.result = r }
        UserDefaults.standard.set(r.exercise, forKey: "rep.lastExercise")
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { y += row + spacing; x = 0; row = 0 }
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}

// MARK: - Timeline

/// Timed efforts: a trim-style bar. Drag the two ends to where the effort
/// starts and stops; the video jumps to each end so you can see it, and the
/// number of seconds follows the window.
struct TimeRangeBar: View {
    @Binding var result: RepResult
    let playback: PlaybackController
    @State private var dragging: Int? = nil   // 0 = start, 1 = end

    var body: some View {
        let d = max(playback.duration, 0.01)
        let a = result.activeStart ?? 0
        let b = result.activeEnd ?? min(d, a + max(1, result.value))
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(mmss(a), systemImage: "flag").labelStyle(.titleAndIcon)
                Spacer()
                Text("Drag the ends to where you start and stop").font(AppFont.ui(12)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Label(mmss(b), systemImage: "flag.checkered")
            }
            .font(AppFont.mono(12)).foregroundStyle(Theme.soft)
            GeometryReader { geo in
                let w = geo.size.width
                let x = { (t: Double) in CGFloat(t / d) * w }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.rule).frame(height: 40)
                    RoundedRectangle(cornerRadius: 8).fill(Theme.guide.opacity(0.22))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.guide, lineWidth: 2))
                        .frame(width: max(x(b) - x(a), 4), height: 40)
                        .offset(x: x(a))
                    Rectangle().fill(Theme.text).frame(width: 2, height: 48)
                        .offset(x: x(playback.currentTime) - 1)
                        .allowsHitTesting(false)
                    handle(at: x(a), active: dragging == 0)
                        .gesture(drag(0, width: w, duration: d))
                        .accessibilityLabel("Start, \(mmss(a))")
                    handle(at: x(b), active: dragging == 1)
                        .gesture(drag(1, width: w, duration: d))
                        .accessibilityLabel("End, \(mmss(b))")
                }
                .frame(height: 48)
            }
            .frame(height: 48)
        }
        .onAppear {
            if result.activeStart == nil { result.fitTimed(duration: playback.duration) }
        }
    }

    private func handle(at x: CGFloat, active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Theme.guide)
            .frame(width: 22, height: 48)
            .overlay(Capsule().fill(Theme.ink.opacity(0.55)).frame(width: 3, height: 18))
            .scaleEffect(active ? 1.12 : 1)
            .contentShape(Rectangle().inset(by: -12))
            .offset(x: x - 11)
            .animation(.easeOut(duration: 0.15), value: active)
    }

    private func drag(_ which: Int, width w: CGFloat, duration d: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if dragging != which { dragging = which; playback.pause(); UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                let t = Double(min(max(g.location.x / w, 0), 1)) * d
                var a = result.activeStart ?? 0, b = result.activeEnd ?? d
                if which == 0 { a = min(t, b - 1) } else { b = max(t, a + 1) }
                result.activeStart = max(0, a)
                result.activeEnd = min(d, b)
                result.value = max(1, (result.activeEnd! - result.activeStart!).rounded())
                playback.seek(to: which == 0 ? result.activeStart! : result.activeEnd!)
            }
            .onEnded { _ in
                // Snap so the clock ticks whole seconds and ends exactly on the number.
                result.setTimedWindow(start: result.activeStart ?? 0, end: result.activeEnd ?? d, duration: d)
                dragging = nil
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
    }
}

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
                        let near = abs(t - playback.currentTime) < 0.35
                        Rectangle().fill(near ? Theme.guide : Theme.text.opacity(0.7))
                            .frame(width: near ? 2.5 : 1.5, height: near ? 14 : 10)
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
    @State private var duration: Double = 0
    @State private var askLength = false

    private var isReply: Bool { result.senderValue != nil }

    /// Free version: over 20 seconds needs Pro, except the first video.
    private var limited: Bool {
        FreeQuota.applies && !FreeQuota.isFirstVideo(projectID, isReply: isReply) && FreeQuota.isTooLong(duration)
    }

    private var quotaLine: String? {
        guard FreeQuota.applies else { return nil }
        if FreeQuota.isFirstVideo(projectID, isReply: isReply) { return "Your first video gets everything in Pro" }
        if limited { return "Free videos are up to 20 s. This one is \(Int(duration.rounded())) s." }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: result.exercise, trailing: "Edit", trailingAction: { app.pop() }) { app.pop() }

            VideoStage(playback: playback, look: look, result: result)
                .padding(.horizontal, 16)
                .onTapGesture { playback.togglePlay() }

            // Everything was set in the three steps; Edit goes back there.
            CreamButton(title: "Publish →") {
                playback.pause()
                save()
                if limited { askLength = true; return }
                store.update(projectID) { $0.exportSettings.clipStart = nil; $0.exportSettings.clipLength = nil }
                app.push(.making(projectID))
            }
            .confirmationDialog("Free videos are up to 20 seconds", isPresented: $askLength, titleVisibility: .visible) {
                Button(FreeQuota.keepLabel(for: result, duration: duration)) {
                    let w = FreeQuota.window(for: result, duration: duration)
                    store.update(projectID) { $0.exportSettings.clipStart = w.start; $0.exportSettings.clipLength = w.length }
                    app.push(.making(projectID))
                }
                Button("Go Pro for the full set") { app.offerPro(.limit) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("REP still counts every rep in your set.")
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, quotaLine == nil ? 8 : 4)
            if let quotaLine {
                Text(quotaLine).font(AppFont.ui(13)).foregroundStyle(Theme.secondary).padding(.bottom, 8)
            }
        }
        .bareScreen()
        .task {
            guard !loaded, let p = store.project(id: projectID), let url = store.url(for: p) else { return }
            loaded = true
            look = p.look ?? RepLook()
            result = p.result ?? RepResult()
            muted = !(p.media?.audioEnabled ?? true)
            duration = p.media?.duration ?? 0
            playback.load(url: url)
            playback.player.isMuted = muted
            playback.togglePlay()
        }
        .onDisappear { playback.pause() }
    }

    private func save() {
        guard loaded else { return }
        let l = look, r = result
        store.update(projectID) { $0.look = l; $0.result = r }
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
            Text(failed == nil ? "Publishing your video" : "That didn't work").font(AppFont.ui(24, .light))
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
        guard var p = store.project(id: projectID) else { return }
        // Free videos carry the small REP mark; Pro videos and your first free video go out clean.
        let reply = p.result?.senderValue != nil
        let free = FreeQuota.applies && !FreeQuota.isFirstVideo(projectID, isReply: reply)
        p.exportSettings.includeWatermark = free
        // Free videos are up to 20 seconds; Pro and the first video keep the whole clip.
        if !free {
            p.exportSettings.clipStart = nil; p.exportSettings.clipLength = nil
        } else if p.exportSettings.clipLength == nil, let d = p.media?.duration, FreeQuota.isTooLong(d) {
            let w = FreeQuota.window(for: p.result, duration: d)
            p.exportSettings.clipStart = w.start; p.exportSettings.clipLength = w.length
        }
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
            FreeQuota.record(projectID, isReply: reply)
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
    @State private var sync: Sync = .idle
    enum Sync: Equatable { case idle, uploading, done, failed(String) }

    private var project: Project? { store.project(id: projectID) }
    private var madeURL: URL { store.media.madeURL(projectID) }
    private var board: ChallengeBoard { .shared }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(trailing: "Done", trailingAction: { app.popToRoot() }) { app.popToRoot() }

            LoopingVideo(url: store.media.hasMade(projectID) ? madeURL : project.flatMap { store.url(for: $0) }, gravity: .resizeAspect)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 40)

            Text("Published").font(AppFont.ui(28, .light)).padding(.top, 18)
            if let r = project?.result {
                Text("\(r.exercise) · \(r.summary)").font(AppFont.ui(15)).foregroundStyle(Theme.secondary).padding(.top, 4)
            }

            VStack(spacing: 10) {
                if session.name.trimmingCharacters(in: .whitespaces).isEmpty {
                    TextField("", text: Binding(get: { session.name }, set: { session.name = String($0.prefix(40)) }),
                              prompt: Text("Your name, so friends know it's you").foregroundStyle(Theme.secondary))
                        .font(AppFont.ui(17)).textContentType(.givenName).submitLabel(.done)
                        .padding(.vertical, 10).overlay(alignment: .bottom) { Rule() }
                }
                // One message: your video, and the link to take it on (or to answer back).
                if let link = challengeLink {
                    ShareLink(item: madeURL, subject: Text(project?.result?.exercise ?? "REP"),
                              message: Text(challengeMessage + "\n" + link.absoluteString)) {
                        Label(replyTo.map { "Send back to \($0)" } ?? "Challenge a friend", systemImage: "paperplane")
                            .font(AppFont.ui(17)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 56).background(Theme.cream, in: Capsule())
                    }
                }
                syncLine
                HStack(spacing: 10) {
                    Button { Task { await saveVideo() } } label: {
                        Text(saving ? "Saving…" : "Save video").font(AppFont.ui(17)).foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 52).overlay(Capsule().stroke(Theme.text))
                    }
                    .buttonStyle(.plain)
                    ShareLink(item: madeURL) {
                        Text("Share video").font(AppFont.ui(17)).foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 52).overlay(Capsule().stroke(Theme.text))
                    }
                }
                if Pro.shared.isAvailable && !Pro.shared.isPro {
                    Button { app.offerPro(.watermark) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles").foregroundStyle(Theme.guide)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Remove the REP mark").font(AppFont.ui(15)).foregroundStyle(Theme.text)
                                Text("Try REP Pro free for a week").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                        }
                        .padding(14)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.rule))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                Button("Save as template") {
                    guard Pro.shared.unlocked else { app.offerPro(.templates); return }
                    templateName = "\(project?.result?.exercise ?? "My") · \(project?.look?.style.title ?? "Quiet")"
                    naming = true
                }
                .font(AppFont.ui(16)).foregroundStyle(Theme.soft).buttonStyle(.plain).padding(.top, 6)
            }
            .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 10)
        }
        .bareScreen()
        .task { await postToScoreboard() }
        .task {
            // Joined through a friend's challenge: offer Pro once, after their first video.
            let key = "rep.sawFirstVideoPaywall"
            guard UserDefaults.standard.bool(forKey: "rep.joinedByChallenge"), !UserDefaults.standard.bool(forKey: key),
                  Pro.shared.isAvailable, !Pro.shared.isPro else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            UserDefaults.standard.set(true, forKey: key)
            app.offerPro(.firstVideo)
        }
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

    @ViewBuilder private var syncLine: some View {
        switch sync {
        case .idle: EmptyView()
        case .uploading:
            HStack(spacing: 8) {
                ProgressView().tint(Theme.text).scaleEffect(0.7)
                Text("Adding your video to the scoreboard…").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
            }
        case .done:
            Label("On the scoreboard", systemImage: "checkmark").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
        case .failed(let why):
            HStack(spacing: 8) {
                Text("Couldn't add it to the scoreboard. \(why)").font(AppFont.ui(13)).foregroundStyle(Theme.secondary).lineLimit(2)
                Button("Try again") { Task { await postToScoreboard(force: true) } }
                    .font(AppFont.ui(13)).foregroundStyle(Theme.text).buttonStyle(.plain)
            }
        }
    }

    /// The shared challenge this video belongs to on the server: the friend's,
    /// when answering one, or a new one made for this video.
    private var shareID: String? {
        guard Backend.shared.isAvailable, let r = project?.result else { return nil }
        if replyTo != nil, let id = r.challengeID, id.hasPrefix("c_") { return id }
        return board.share(for: projectID)
    }

    /// Posts your result and video, once, so everyone in the challenge sees it.
    private func postToScoreboard(force: Bool = false) async {
        guard Backend.shared.isAvailable, let r = project?.result, store.media.hasMade(projectID) else { return }
        let postedKey = "rep.posted." + projectID.uuidString
        if UserDefaults.standard.bool(forKey: postedKey) && !force { sync = .done; return }

        // Answering a friend's shared challenge, or sending a new one.
        var serverID = shareID
        var create: (title: String, metric: String, target: Double, cover: String?, rules: String)? = nil
        if serverID == nil {
            let item = localItem
            let sid = Backend.newChallengeID()
            board.setShare(sid, for: projectID)
            serverID = sid
            if let item {
                board.link(server: sid, to: item.id)
            } else {
                // A one-off exercise: give it a page of its own here.
                let c = linkChallenge(id: sid)
                CustomChallenges.shared.keepReceived(c, from: nil, cover: cover)
                store.recordAttempt(challenge: c, result: r.value, projectID: projectID)
            }
            create = (r.exercise, r.unit == .reps ? "reps" : (r.unit == .sec ? "duration" : "weight"),
                      item?.target ?? r.value, cover, item?.rules ?? "Results are self-reported.")
        }
        guard let sid = serverID else { return }
        sync = .uploading
        do {
            try await Backend.shared.ensureSession()
            if let c = create, !(UserDefaults.standard.bool(forKey: "rep.created." + sid)) {
                try await Backend.shared.createChallenge(id: sid, title: c.title, metric: c.metric, target: c.target, cover: c.cover, rules: c.rules)
                UserDefaults.standard.set(true, forKey: "rep.created." + sid)
            }
            let name = session.name.trimmingCharacters(in: .whitespaces)
            await Backend.shared.saveName(name)
            try await Backend.shared.postEntry(challengeID: sid, name: name.isEmpty ? "A friend" : name, result: r.value, video: madeURL)
            UserDefaults.standard.set(true, forKey: postedKey)
            sync = .done
        } catch {
            sync = .failed(error.localizedDescription)
        }
    }

    /// This video's challenge here: the one taken on, or the library one for its exercise.
    private var localItem: ChallengeItem? {
        guard let r = project?.result else { return nil }
        return r.challengeID.flatMap(ChallengeItem.find) ?? ChallengeItem.forExercise(r.exercise)
    }

    private var cover: String? {
        let c = localItem?.cover ?? project?.result.flatMap { ChallengeItem.forExerciseInLibrary($0.exercise)?.cover }
        return c == "custom" ? nil : c
    }

    private func linkChallenge(id: String?) -> Challenge {
        let r = project?.result ?? RepResult()
        if let item = localItem {
            var c = item.linkChallenge
            if let id { c.id = id }
            return c
        }
        return Challenge(id: id ?? ("x-" + String(r.exercise.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(30))),
                         title: r.exercise, exercise: r.exercise, category: .strength,
                         metric: r.unit == .reps ? .reps : (r.unit == .sec ? .duration : .weight),
                         rules: ["Results are self-reported."], suggestedTarget: r.value)
    }

    /// Who to answer, when this video takes on a friend's challenge.
    private var replyTo: String? {
        guard let r = project?.result, r.senderValue != nil else { return nil }
        return r.senderName
    }

    private var challengeLink: URL? {
        guard let p = project, let r = p.result else { return nil }
        let payload = ChallengePayload(challenge: linkChallenge(id: shareID), senderName: session.name.isEmpty ? nil : session.name,
                                       senderResult: r.value, collection: .editorial, accent: p.look?.color ?? .lime,
                                       layers: [], createdAt: Date(), reply: replyTo != nil ? true : nil, cover: cover)
        return try? ChallengeLinkCodec.url(for: payload)
    }

    private var challengeMessage: String {
        guard let r = project?.result else { return "Your turn." }
        if let who = replyTo { return "\(who), I did \(r.summary) of \(r.exercise.lowercased()). Tap to add it to your scoreboard:" }
        return "I did \(r.summary) of \(r.exercise.lowercased()). Your turn:"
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
