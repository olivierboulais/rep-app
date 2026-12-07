import SwiftUI
import UIKit

struct ChallengesScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @State private var filter = "All"

    private var items: [ChallengeItem] {
        switch filter {
        case "All": return ChallengeItem.all
        case "Yours": return ChallengeItem.all.filter(\.isCustom)
        default: return ChallengeItem.all.filter { $0.category.rawValue == filter && !$0.isCustom }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Challenges").font(AppFont.ui(34, .light))
                    Spacer()
                    Button { app.push(.search) } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.text).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search")
                }
                .padding(.top, 8)


                // This week's pick.
                let f = ChallengeItem.featured
                Button { app.push(.challenge(f.id)) } label: {
                    ZStack(alignment: .bottomLeading) {
                        FillImage(image: f.coverImage)
                        LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("THIS WEEK").font(AppFont.ui(11)).foregroundStyle(Theme.soft)
                            Text(f.name).font(AppFont.ui(30, .light))
                            Text(ChallengeItem.levelNames.enumerated().map { "\($1) \(f.text(f.levels[$0]))" }.joined(separator: " · "))
                                .font(AppFont.ui(13)).foregroundStyle(Theme.soft)
                        }
                        .padding(16)
                    }
                    .frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .padding(.top, 14)

                CreamButton(title: "Create a challenge", systemImage: "plus") { app.push(.newChallenge) }
                    .padding(.top, 12)

                ScrollView(.horizontal, showsIndicators: false) {
                    TextTabs(items: ["All", "Yours"] + TrainingCategory.allCases.map(\.rawValue), selection: $filter, size: 20)
                }
                .padding(.top, 24)

                if items.isEmpty {
                    VStack(spacing: 10) {
                        Text("No challenges of your own yet").font(AppFont.ui(18, .light))
                        Text("Make one up: 100 burpees, a 2-minute wall sit, anything.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                        Button("Create a challenge") { app.push(.newChallenge) }.font(AppFont.ui(15)).foregroundStyle(Theme.text).buttonStyle(.plain).padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(items) { c in
                            Button { app.push(.challenge(c.id)) } label: { ChallengeCard(item: c, width: nil, height: 220) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 18)
                }

                Button(action: pasteLink) {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                        Text("Got a challenge link? Paste it")
                        Spacer()
                    }
                    .font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                    .padding(.horizontal, 14).frame(height: 46)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.rule))
                }
                .buttonStyle(.plain)
                .padding(.top, 24)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .bareScreen()
    }

    /// Links can't open the app yet (no website), so testers paste them.
    private func pasteLink() {
        let pb = UIPasteboard.general
        let candidate = pb.url ?? pb.string.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard let url = candidate, let payload = try? ChallengeLinkCodec.decode(url) else {
            app.say("No challenge link on the clipboard")
            return
        }
        store.incomingChallenge = payload
        app.push(.received)
    }
}

// MARK: - Create

struct NewChallengeScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @State private var name = ""
    @State private var unit: LookUnit = .reps
    @State private var target: Double = 20
    @State private var category: TrainingCategory = .strength
    @State private var rules = ""
    enum Field { case name, rules }
    @FocusState private var focus: Field?

    private let ideas: [(String, LookUnit, Double, TrainingCategory)] = [
        ("100 burpees", .reps, 100, .cardio), ("Max push-ups", .reps, 30, .strength), ("2-minute wall sit", .sec, 120, .mobility),
        ("50 air squats", .reps, 50, .strength), ("1-minute dead hang", .sec, 60, .mobility), ("Heaviest deadlift", .lb, 225, .strength),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "New challenge") { app.pop() }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Name it").font(AppFont.ui(24, .light))
                        TextField("", text: $name, prompt: Text("e.g. 100 burpees").foregroundStyle(Theme.secondary))
                            .font(AppFont.ui(22)).focused($focus, equals: .name).submitLabel(.done)
                            .padding(.vertical, 10).overlay(alignment: .bottom) { Rule() }
                            .onChange(of: name) { _, v in if v.count > 40 { name = String(v.prefix(40)) } }
                        FlowLayout(spacing: 8) {
                            ForEach(ideas, id: \.0) { idea in
                                Chip(title: idea.0, selected: name == idea.0, small: true) {
                                    name = idea.0; unit = idea.1; target = idea.2; category = idea.3
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        label("Measured in")
                        HStack(spacing: 8) {
                            Chip(title: "Reps", selected: unit == .reps, small: true) { setUnit(.reps) }
                            Chip(title: "Time", selected: unit == .sec, small: true) { setUnit(.sec) }
                            Chip(title: "Weight (lb)", selected: unit == .lb, small: true) { setUnit(.lb) }
                            Chip(title: "kg", selected: unit == .kg, small: true) { setUnit(.kg) }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        label("Target")
                        HStack(spacing: 18) {
                            round("minus") { target = max(1, target - stepSize) }
                            VStack(spacing: 0) {
                                Text(unit == .sec ? mmss(target) : LookEvaluator.format(target, unit: unit)).font(AppFont.mono(40, light: true))
                                Text(unit == .sec ? "min:sec" : unit.short).font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
                            }
                            .frame(minWidth: 110)
                            round("plus") { target += stepSize }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        label("Type")
                        HStack(spacing: 8) {
                            ForEach(TrainingCategory.allCases, id: \.self) { c in
                                Chip(title: c.rawValue, selected: category == c, small: true) { category = c }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        label("Rules (optional)")
                        TextField("", text: $rules, prompt: Text("e.g. Chest to the floor every rep").foregroundStyle(Theme.secondary), axis: .vertical)
                            .font(AppFont.ui(16)).lineLimit(2...4).focused($focus, equals: .rules)
                            .padding(.vertical, 10).overlay(alignment: .bottom) { Rule() }
                            .onChange(of: rules) { _, v in if v.count > 140 { rules = String(v.prefix(140)) } }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)

            CreamButton(title: "Create challenge") { create() }
                .disabled(trimmed.isEmpty)
                .opacity(trimmed.isEmpty ? 0.4 : 1)
                .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .bareScreen()
        .onAppear { focus = .name }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var stepSize: Double { unit == .sec ? 5 : (unit == .reps ? 1 : (unit == .kg ? 2.5 : 5)) }

    private func setUnit(_ u: LookUnit) {
        guard u != unit else { return }
        unit = u
        target = u == .sec ? 60 : (u == .reps ? 20 : (u == .kg ? 60 : 135))
    }

    private func label(_ t: String) -> some View {
        Text(t.uppercased()).font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
    }

    private func round(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.text)
                .frame(width: 48, height: 48).overlay(Circle().stroke(Theme.outline))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }

    private func create() {
        focus = nil
        let item = CustomChallenges.shared.add(name: trimmed, unit: unit, target: target, category: category,
                                               rules: rules.trimmingCharacters(in: .whitespacesAndNewlines))
        app.replaceTop(with: .challenge(item.id))
        app.say("Challenge created")
    }
}

// MARK: - Detail

struct ChallengeDetailScreen: View {
    let challengeID: String
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @State private var level = 1
    @State private var confirmDelete = false
    @State private var playing: ChallengeBoard.Entry?
    @Environment(Session.self) private var session
    private var board: ChallengeBoard { .shared }

    var body: some View {
        if let c = ChallengeItem.find(challengeID) {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ZStack(alignment: .bottomLeading) {
                            FillImage(image: c.coverImage)
                            LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 6) {
                                CategoryLabel(category: c.category)
                                Text(c.name).font(AppFont.ui(40, .light))
                                Text(c.focus).font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                            }
                            .padding(18)
                        }
                        .frame(height: 400)

                        VStack(alignment: .leading, spacing: 22) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("PICK YOUR LEVEL").font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
                                HStack(spacing: 8) {
                                    ForEach(0..<min(3, c.levels.count), id: \.self) { i in
                                        Button { level = i } label: {
                                            VStack(spacing: 4) {
                                                Text(ChallengeItem.levelNames[i]).font(AppFont.ui(13))
                                                Text(c.unit == .sec ? mmss(c.levels[i]) : LookEvaluator.format(c.levels[i], unit: c.unit))
                                                    .font(AppFont.mono(22, light: true))
                                                Text(c.unit.short).font(AppFont.ui(11))
                                            }
                                            .foregroundStyle(level == i ? Theme.ink : Theme.text)
                                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                                            .background(level == i ? Theme.cream : Color.clear, in: RoundedRectangle(cornerRadius: 14))
                                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(level == i ? Theme.cream : Theme.outline))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            scoreboard(c)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("HOW IT WORKS").font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
                                Text(c.rules).font(AppFont.ui(17)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                                Text("Film it, publish your video, then share the challenge with a friend.").font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
                            }
                            videoStrip(c)
                            Text("Go at your own pace. Stop if anything hurts.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                        }
                        .padding(18)
                        .padding(.bottom, 120)
                    }
                }
                .ignoresSafeArea(edges: .top)

                HStack {
                    BackArrow { app.pop() }
                    Spacer()
                    if let link = shareLink(c) {
                        ShareLink(item: link, message: Text(shareMessage(c))) {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 19, weight: .light)).foregroundStyle(Theme.text)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Share this challenge")
                    }
                    if c.isCustom {
                        Button { confirmDelete = true } label: {
                            Image(systemName: "trash").font(.system(size: 19, weight: .light)).foregroundStyle(Theme.text)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete this challenge")
                    }
                }
                .padding(.horizontal, 14)
            }
            .safeAreaInset(edge: .bottom) {
                CreamButton(title: "Take it on · \(c.text(c.levels[min(level, c.levels.count - 1)]))") { accept(c) }
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .bareScreen()
            .sheet(item: $playing) { e in FriendVideoSheet(entry: e, unit: c.unit) }
            .task(id: challengeID) { await refresh(c) }
            .refreshable { await refresh(c) }
            .confirmationDialog("Delete \(c.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { CustomChallenges.shared.delete(c.id); app.pop() }
            }
        } else {
            VStack { TopBar { app.pop() }; Spacer(); Text("Challenge not found").foregroundStyle(Theme.secondary); Spacer() }.bareScreen()
        }
    }

    struct Row: Identifiable {
        let id: String
        let name: String
        let result: Double
        let isYou: Bool
        let entry: ChallengeBoard.Entry?
    }

    /// You and every friend who took it on, best first. Results are self-reported.
    private func rows(_ c: ChallengeItem) -> [Row] {
        var out = board.entries(for: c.id).map { Row(id: $0.id.uuidString, name: $0.name, result: $0.result, isYou: false, entry: $0) }
        if let best = store.bestResult(for: c.id) { out.append(Row(id: "you", name: "You", result: best, isYou: true, entry: nil)) }
        return out.sorted { $0.result > $1.result }
    }

    @ViewBuilder private func scoreboard(_ c: ChallengeItem) -> some View {
        let list = rows(c)
        VStack(alignment: .leading, spacing: 10) {
            Text("SCOREBOARD").font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
            if list.isEmpty {
                Text("No one yet. Take it on, then share it with a friend.").font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(AppFont.mono(15)).foregroundStyle(Theme.secondary).frame(width: 20, alignment: .leading)
                    Text(r.name).font(AppFont.ui(17)).foregroundStyle(r.isYou ? Theme.text : Theme.soft).lineLimit(1)
                    Spacer()
                    if let e = r.entry, !e.hasVideo, e.remoteID == nil {
                        Button { app.openLibrary(purpose: .friendVideo(e.id)) } label: {
                            Label("Add video", systemImage: "plus").font(AppFont.ui(13)).foregroundStyle(Theme.text)
                                .padding(.horizontal, 10).frame(height: 30).overlay(Capsule().stroke(Theme.outline))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(r.name)'s video")
                    }
                    Text(c.text(r.result)).font(AppFont.mono(17))
                }
                .frame(minHeight: 36)
                .contextMenu { if let e = r.entry { friendMenu(e) } }
            }
        }
    }

    /// Everyone's videos: yours, and the ones you added for friends.
    @ViewBuilder private func videoStrip(_ c: ChallengeItem) -> some View {
        let mine = videos(c)
        let theirs = board.entries(for: c.id).filter(\.hasVideo)
        if !mine.isEmpty || !theirs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("VIDEOS").font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(mine) { p in
                            Button { app.push(.watch(p.id)) } label: { clipCard(url: store.url(for: p), name: "You", value: p.result.map { c.text($0.value) } ?? "") }
                                .buttonStyle(.plain)
                        }
                        ForEach(theirs) { e in
                            Button { playing = e } label: { friendCard(e, value: c.text(e.result)) }
                                .buttonStyle(.plain)
                                .contextMenu { friendMenu(e) }
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }

    /// Brings in everyone's results from the server for this challenge.
    private func refresh(_ c: ChallengeItem) async {
        let backend = Backend.shared
        guard backend.isAvailable, backend.userID != nil else { return }
        for sid in board.serverIDs(for: c.id) {
            if let list = try? await backend.entries(challengeID: sid) {
                board.merge(list, into: c.id, me: backend.userID)
            }
        }
    }

    @ViewBuilder private func friendMenu(_ e: ChallengeBoard.Entry) -> some View {
        if let rid = e.remoteID, let uid = e.userID {
            Button("Report video", systemImage: "flag") {
                Task {
                    try? await Backend.shared.report(entryID: rid, userID: uid, reason: "Reported from the challenge page")
                    board.remove(e.id)
                    app.say("Thanks. We'll take a look.")
                }
            }
            Button("Block \(e.name)", systemImage: "hand.raised", role: .destructive) {
                Task {
                    try? await Backend.shared.block(userID: uid)
                    board.removeAll(fromUser: uid)
                    app.say("\(e.name) is blocked")
                }
            }
        } else {
            Button("Remove \(e.name)", systemImage: "trash", role: .destructive) { board.remove(e.id) }
        }
    }

    @ViewBuilder private func friendCard(_ e: ChallengeBoard.Entry, value: String) -> some View {
        if let file = e.videoFile {
            clipCard(url: store.media.url(for: file), name: e.name, value: value)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                RemoteThumb(path: e.videoPath)
                    .frame(width: 110, height: 110 * 16 / 9)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(e.name).font(AppFont.ui(14)).lineLimit(1)
                Text(value).font(AppFont.mono(12)).foregroundStyle(Theme.secondary)
            }
            .frame(width: 110, alignment: .leading)
        }
    }

    private func clipCard(url: URL?, name: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProjectThumb(url: url)
                .frame(width: 110, height: 110 * 16 / 9)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(name).font(AppFont.ui(14)).lineLimit(1)
            Text(value).font(AppFont.mono(12)).foregroundStyle(Theme.secondary)
        }
        .frame(width: 110, alignment: .leading)
    }

    /// Your videos for this challenge, newest first.
    private func videos(_ c: ChallengeItem) -> [Project] {
        store.projects.filter { $0.result?.challengeID == c.id && $0.publishedAt != nil }
            .sorted { ($0.publishedAt ?? $0.createdAt) > ($1.publishedAt ?? $1.createdAt) }
    }

    /// The challenge at the chosen level, with your best if you've done it.
    private func shareLink(_ c: ChallengeItem) -> URL? {
        let t = c.levels[min(level, c.levels.count - 1)]
        let payload = ChallengePayload(challenge: c.linkChallenge(target: t), senderName: session.name.isEmpty ? nil : session.name,
                                       senderResult: store.bestResult(for: c.id), collection: .editorial, accent: RepLook.palette[0].color,
                                       layers: [], createdAt: Date())
        return try? ChallengeLinkCodec.url(for: payload)
    }

    private func shareMessage(_ c: ChallengeItem) -> String {
        let t = c.text(c.levels[min(level, c.levels.count - 1)])
        if let best = store.bestResult(for: c.id) { return "I did \(c.text(best)) of \(c.name.lowercased()). Your turn." }
        return "\(c.name): \(t). Are you in?"
    }

    private func accept(_ c: ChallengeItem) {
        var p = Project(name: c.name)
        p.look = RepLook(style: .quiet)
        p.result = RepResult(exercise: c.name, value: c.levels[min(level, c.levels.count - 1)], unit: c.unit, challengeID: c.id)
        store.save(p)
        app.push(.attempt(p.id))
    }
}

// MARK: - Received

struct ReceivedScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @State private var signingIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TopBar { store.incomingChallenge = nil; app.pop() }
            if let payload = store.incomingChallenge {
                let unit = unit(for: payload.challenge.metric)
                let item = ChallengeItem.find(payload.challenge.id)
                ZStack(alignment: .bottomLeading) {
                    FillImage(image: item?.coverImage ?? payload.cover.flatMap { BundleMedia.image("cover-" + $0) } ?? BundleMedia.image("cover-ropes"))
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(payload.reply == true ? "\((payload.senderName ?? "A friend").uppercased()) TOOK ON YOUR CHALLENGE"
                             : "\((payload.senderName ?? "A friend").uppercased()) CHALLENGED YOU").font(AppFont.ui(12)).foregroundStyle(Theme.soft)
                        Text(payload.challenge.title).font(AppFont.ui(36, .light))
                        if payload.senderResult == nil {
                            Text("TARGET").font(AppFont.ui(12)).foregroundStyle(Theme.soft)
                        }
                        Text("\(LookEvaluator.format(payload.senderResult ?? payload.challenge.suggestedTarget, unit: unit)) \(unit.short)")
                            .font(AppFont.mono(44, light: true))
                    }
                    .padding(18)
                }
                .frame(height: 380)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 10) {
                    if payload.reply != true {
                        ForEach(payload.challenge.rules, id: \.self) { r in
                            Text(r).font(AppFont.ui(16)).foregroundStyle(Theme.soft)
                        }
                    }
                    if payload.reply == true {
                        Text("Their video is in your chat. Save it, then add it to the scoreboard. Results are self-reported.")
                            .font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                    } else if payload.senderResult != nil {
                        Text("Their result is self-reported.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(18)

                Spacer()
                if payload.reply == true {
                    CreamButton(title: "See the scoreboard") { addReply(payload) }
                        .padding(.horizontal, 16)
                } else {
                    CreamButton(title: "Accept") {
                        // Taking on a friend's challenge needs an account, so results can travel both ways.
                        if Backend.shared.isAvailable && !Backend.shared.isSignedIn { signingIn = true } else { accept(payload) }
                    }
                    .padding(.horizontal, 16)
                    .sheet(isPresented: $signingIn) { SignInSheet { accept(payload) } }
                }
                Button("Not now") { store.incomingChallenge = nil; app.pop() }
                    .font(AppFont.ui(16)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
                Spacer()
                Text("This challenge link didn't work.").font(AppFont.ui(16)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .bareScreen()
    }

    private func unit(for m: ChallengeMetric) -> LookUnit {
        switch m {
        case .reps: return .reps
        case .duration: return .sec
        case .weight: return .kg
        }
    }

    /// A friend's answer to your challenge: their score goes on its scoreboard.
    private func addReply(_ payload: ChallengePayload) {
        CustomChallenges.shared.keepReceived(payload.challenge, from: nil, cover: payload.cover)
        if let r = payload.senderResult {
            ChallengeBoard.shared.record(challengeID: payload.challenge.id, name: payload.senderName ?? "A friend", result: r)
        }
        store.incomingChallenge = nil
        app.replaceTop(with: .challenge(payload.challenge.id))
    }

    private func accept(_ payload: ChallengePayload) {
        let u = unit(for: payload.challenge.metric)
        // Keep the challenge, and the sender's score, so it's all on its page later.
        CustomChallenges.shared.keepReceived(payload.challenge, from: payload.senderName ?? "a friend", cover: payload.cover)
        if let r = payload.senderResult {
            ChallengeBoard.shared.record(challengeID: payload.challenge.id, name: payload.senderName ?? "A friend", result: r)
        }
        var p = Project(name: payload.challenge.exercise)
        p.look = payload.senderResult == nil ? RepLook(style: .quiet)
            : RepLook(style: .challenge, color: payload.accent, x: 0.056, y: 0.72)
        p.result = RepResult(exercise: payload.challenge.exercise, value: payload.senderResult ?? payload.challenge.suggestedTarget, unit: u,
                             senderName: payload.senderResult == nil ? nil : (payload.senderName ?? "Friend"), senderValue: payload.senderResult,
                             challengeID: payload.challenge.id)
        store.save(p)
        store.incomingChallenge = nil
        app.replaceTop(with: .attempt(p.id))
    }
}

// MARK: - Your attempt

struct AttemptScreen: View {
    let projectID: UUID
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store

    var body: some View {
        let p = store.project(id: projectID)
        let item = p?.result?.challengeID.flatMap(ChallengeItem.find)
        VStack(alignment: .leading, spacing: 0) {
            TopBar(title: "Your attempt") { app.pop() }
            VStack(alignment: .leading, spacing: 10) {
                Text(p?.result?.exercise ?? "Challenge").font(AppFont.ui(36, .light))
                if let r = p?.result {
                    Text(r.senderValue != nil
                         ? "Beat \(r.senderName ?? "their") \(r.summary). Film the whole set."
                         : "Target \(r.summary). Film the whole set.")
                        .font(AppFont.ui(17)).foregroundStyle(Theme.soft)
                }
            }
            .padding(.horizontal, 18).padding(.top, 10)

            FillImage(image: item?.coverImage ?? BundleMedia.image("cover-ropes"))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(
                    VStack(spacing: 8) {
                        Image(systemName: "iphone.gen3").font(.system(size: 34, weight: .ultraLight))
                        Text("Prop your phone up, side on.\nWe'll count it after.").font(AppFont.ui(15)).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Theme.text)
                )
                .padding(16)

            VStack(spacing: 10) {
                CreamButton(title: "Record now", systemImage: "record.circle") {
                    app.openCamera(purpose: .attempt(projectID))
                }
                OutlineButton(title: "Choose from library", systemImage: "photo.on.rectangle") {
                    app.openLibrary(purpose: .attempt(projectID))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .bareScreen()
    }
}

/// Plays a friend's video from a challenge's scoreboard.
struct FriendVideoSheet: View {
    let entry: ChallengeBoard.Entry
    let unit: LookUnit
    @Environment(ProjectStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var remote: URL?

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(AppFont.ui(22, .light))
                    Text("\(LookEvaluator.format(entry.result, unit: unit)) \(unit.short) · self-reported").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .light)).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(Theme.text).accessibilityLabel("Close")
            }
            LoopingVideo(url: entry.videoFile.map { store.media.url(for: $0) } ?? remote, gravity: .resizeAspect, muted: false)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay { if entry.videoFile == nil && remote == nil { ProgressView().tint(Theme.text) } }
        }
        .task {
            if entry.videoFile == nil, let path = entry.videoPath { remote = try? await Backend.shared.videoURL(path: path) }
        }
        .padding(16)
        .background(Theme.sheet.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}

/// A still from a challenge video on the server.
struct RemoteThumb: View {
    let path: String?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            FillImage(image: image)
            if image == nil { Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(Theme.secondary) }
        }
        .background(Theme.sheet)
        .task(id: path) {
            guard let path, let url = try? await Backend.shared.videoURL(path: path) else { return }
            image = await Thumbnails.shared.image(for: url)
        }
    }
}
