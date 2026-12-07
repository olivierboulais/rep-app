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
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .padding(.horizontal, 16)

            Timeline(playback: playback, result: result)
                .padding(.horizontal, 24).padding(.top, 10)

            panel
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
                .animation(.easeOut(duration: 0.2), value: step)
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
            CreamButton(title: "Next", height: 52) {
                useCustomExercise()
                goTo(2)
            }
            .padding(.top, 4)
        }
    }

    private var numberStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your number").font(AppFont.ui(24, .light))
                Spacer()
                TextTabs(items: ["Reps", "Time", "Weight"], selection: Binding(
                    get: { result.unit == .reps ? "Reps" : (result.unit == .sec ? "Time" : "Weight") },
                    set: { setKind($0) }), size: 16)
            }

            countLine

            HStack(spacing: 18) {
                stepButton("minus") { bump(-1) }
                Text(result.valueText).font(AppFont.mono(44, light: true)).frame(minWidth: 96)
                    .contentTransition(.numericText())
                stepButton("plus") { bump(1) }
                Spacer()
                if result.unit == .kg || result.unit == .lb {
                    unitPicker(selection: Binding(get: { result.unit }, set: { result.unit = $0 }))
                } else {
                    Text(result.unit.short).font(AppFont.ui(17)).foregroundStyle(Theme.secondary)
                }
            }

            if result.unit == .reps { repMarksRow }
            if result.unit == .reps { weightRow }
            if result.unit == .sec || result.unit == .reps { timingRow }

            CreamButton(title: "Next", height: 52) { goTo(3) }
                .padding(.top, 2)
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
                Text(foundText).font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                Spacer()
                Button("Count again") { Task { await runDetection(force: true) } }
                    .font(AppFont.ui(14)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        case .none:
            HStack {
                Text("Couldn't count this clip. Set your number below.").font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                Spacer()
                Button("Try again") { Task { await runDetection(force: true) } }
                    .font(AppFont.ui(14)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        case .idle:
            Text(result.unit == .kg || result.unit == .lb ? "The weight stays on screen for the whole video." : "Set your number below.")
                .font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
        }
    }

    private var foundText: String {
        guard let s = suggestion else { return "" }
        if s.unit == .reps { return "We counted \(Int(s.value)) reps. Adjust if needed." }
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

    /// Add a missed rep where the video is paused, or remove a wrong one.
    private var repMarksRow: some View {
        HStack(spacing: 10) {
            Button { addMark() } label: {
                Label("Rep at \(mmss(playback.currentTime))", systemImage: "plus")
                    .font(AppFont.ui(15)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 14).frame(height: 38)
                    .overlay(Capsule().stroke(Theme.outline))
            }
            .disabled(markAtPlayhead != nil)
            .opacity(markAtPlayhead != nil ? 0.4 : 1)
            if let m = markAtPlayhead {
                Button { removeMark(m) } label: {
                    Label("Remove this rep", systemImage: "minus")
                        .font(AppFont.ui(15)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 14).frame(height: 38)
                        .overlay(Capsule().stroke(Theme.outline))
                }
            }
            Spacer()
        }
        .buttonStyle(.plain)
    }

    private func addMark() {
        playback.pause()
        let wasCounted = Int(result.value) == result.repTimes.count
        result.repTimes = (result.repTimes + [playback.currentTime]).sorted()
        if wasCounted || result.value < Double(result.repTimes.count) { result.value = Double(result.repTimes.count) }
        result.confirmed = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func removeMark(_ m: Double) {
        let wasCounted = Int(result.value) == result.repTimes.count
        result.repTimes.removeAll { $0 == m }
        if wasCounted { result.value = Double(result.repTimes.count) }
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

    private var timingRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                timeButton("Counter starts", result.activeStart ?? 0) {
                    playback.pause()
                    result.activeStart = min(playback.currentTime, (result.activeEnd ?? .infinity) - 0.5)
                }
                if result.unit == .sec {
                    timeButton("Ends", result.activeEnd ?? playback.duration) {
                        playback.pause()
                        result.activeEnd = max(playback.currentTime, (result.activeStart ?? 0) + 0.5)
                    }
                } else {
                    Button { startTapping() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TAP ALONG").font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
                            Text(result.repTimes.isEmpty ? "Mark reps" : "\(result.repTimes.count) marked").font(AppFont.ui(17))
                            Text("Tap once per rep").font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.rule))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.text)
                }
            }
            if result.unit == .sec {
                HStack(spacing: 8) {
                    Text("Clock").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                    Chip(title: "Counts up", selected: result.countUp == true, small: true) { result.countUp = true }
                    Chip(title: "Counts down", selected: result.countUp != true, small: true) { result.countUp = nil }
                }
            }
            Text("Scrub the video to where your set starts, then tap Counter starts.")
                .font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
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

    /// Shows a time; tapping it sets it to where the video is paused.
    private func timeButton(_ label: String, _ t: Double, set: @escaping () -> Void) -> some View {
        Button(action: set) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label.uppercased()).font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
                Text(mmss(t)).font(AppFont.mono(17))
                Text("Tap to set here").font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.rule))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
    }

    private var lookStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Make it yours").font(AppFont.ui(24, .light))
            Text("Drag it on the video. Pinch or slide to resize.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
            HStack(spacing: 12) {
                Image(systemName: "textformat.size.smaller").foregroundStyle(Theme.secondary)
                Slider(value: $look.scale, in: 0.5...2.4)
                Image(systemName: "textformat.size.larger").foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Size")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LookStyle.available(forChallenge: result.senderValue != nil)) { s in
                        Chip(title: s.title, selected: look.style == s, small: true) { look.style = s }
                    }
                }
            }
            HStack(spacing: 12) {
                Text("Colour").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                ForEach(RepLook.palette, id: \.name) { item in
                    Button { look.color = item.color } label: {
                        Circle().fill(Color(item.color)).frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Theme.text, lineWidth: look.color == item.color ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                }
            }
            HStack(spacing: 8) {
                Text("Label").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                ForEach(LabelMode.allCases) { m in
                    Chip(title: m.title, selected: look.labelMode == m, small: true) {
                        look.labelMode = m
                        typing = m == .custom
                    }
                }
            }
            HStack(spacing: 8) {
                Text("Behind").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                ForEach(RepLook.Backdrop.allCases) { b in
                    Chip(title: b.title, selected: look.backdrop == b, small: true) { look.backdrop = b }
                }
            }
            if look.labelMode == .custom {
                TextField("", text: $look.customLabel, prompt: Text("Your label, up to 24 characters").foregroundStyle(Theme.secondary))
                    .font(AppFont.ui(17))
                    .focused($typing)
                    .submitLabel(.done)
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Rule() }
                    .onChange(of: look.customLabel) { _, v in if v.count > 24 { look.customLabel = String(v.prefix(24)) } }
            }
            CreamButton(title: "Preview →", height: 52) {
                typing = false
                playback.pause()
                app.push(.preview(projectID))
            }
            .padding(.top, 2)
        }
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
        if unit != .sec { result.activeStart = nil; result.activeEnd = nil }
        if unit == .kg || unit == .lb { detect = .idle; if result.value < 5 { result.value = 35 } }
        else { Task { await runDetection(force: true) } }
    }

    private func bump(_ dir: Double) {
        let stepSize = result.unit == .kg ? 2.5 : (result.unit == .lb ? 5 : 1)
        result.value = max(0, result.value + dir * stepSize)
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
        playback.load(url: url)
        // Challenge attempts already know the exercise.
        if result.challengeID != nil { step = 2 }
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

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: result.exercise, trailing: "Edit", trailingAction: { app.pop() }) { app.pop() }

            VideoStage(playback: playback, look: look, result: result)
                .padding(.horizontal, 16)
                .onTapGesture { playback.togglePlay() }

            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LookStyle.available(forChallenge: result.senderValue != nil)) { s in
                            Chip(title: s.title, selected: look.style == s, small: true) { look.style = s }
                        }
                    }
                }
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
