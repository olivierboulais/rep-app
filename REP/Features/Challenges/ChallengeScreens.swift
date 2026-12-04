import SwiftUI
import UIKit

struct ChallengesScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @State private var filter = "All"

    private var items: [ChallengeItem] {
        filter == "All" ? ChallengeItem.all : ChallengeItem.all.filter { $0.category.rawValue == filter }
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

                ScrollView(.horizontal, showsIndicators: false) {
                    TextTabs(items: ["All"] + TrainingCategory.allCases.map(\.rawValue), selection: $filter, size: 20)
                }
                .padding(.top, 10)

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
                .padding(.top, 18)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(items) { c in
                        Button { app.push(.challenge(c.id)) } label: { ChallengeCard(item: c, width: nil, height: 230) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 18)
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

// MARK: - Detail

struct ChallengeDetailScreen: View {
    let challengeID: String
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store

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
                                Text(c.meta).font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                            }
                            .padding(18)
                        }
                        .frame(height: 420)

                        VStack(alignment: .leading, spacing: 22) {
                            HStack(spacing: 0) {
                                stat("Target", "\(LookEvaluator.format(c.target, unit: c.unit)) \(c.unit.short)")
                                stat("Your best", store.bestResult(for: c.id).map { "\(LookEvaluator.format($0, unit: c.unit)) \(c.unit.short)" } ?? "—")
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                Text("HOW IT WORKS").font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
                                Text(c.rules).font(AppFont.ui(17)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                            }
                            Text("Go at your own pace. Stop if anything hurts.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                        }
                        .padding(18)
                        .padding(.bottom, 120)
                    }
                }
                .ignoresSafeArea(edges: .top)

                HStack { BackArrow { app.pop() }; Spacer() }.padding(.horizontal, 14)
            }
            .safeAreaInset(edge: .bottom) {
                CreamButton(title: "Take the challenge") { accept(c) }
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .bareScreen()
        } else {
            Text("Challenge not found").bareScreen()
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
            Text(value).font(AppFont.mono(26, light: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accept(_ c: ChallengeItem) {
        var p = Project(name: c.name)
        p.look = RepLook(style: .quiet)
        p.result = RepResult(exercise: c.name, value: c.target, unit: c.unit, challengeID: c.id)
        store.save(p)
        app.push(.attempt(p.id))
    }
}

// MARK: - Received

struct ReceivedScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TopBar { store.incomingChallenge = nil; app.pop() }
            if let payload = store.incomingChallenge {
                let unit = unit(for: payload.challenge.metric)
                let item = ChallengeItem.find(payload.challenge.id)
                ZStack(alignment: .bottomLeading) {
                    FillImage(image: item?.coverImage ?? BundleMedia.image("cover-ropes"))
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\((payload.senderName ?? "A friend").uppercased()) CHALLENGED YOU").font(AppFont.ui(12)).foregroundStyle(Theme.soft)
                        Text(payload.challenge.title).font(AppFont.ui(36, .light))
                        Text("\(LookEvaluator.format(payload.senderResult, unit: unit)) \(unit.short)")
                            .font(AppFont.mono(44, light: true))
                    }
                    .padding(18)
                }
                .frame(height: 380)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(payload.challenge.rules, id: \.self) { r in
                        Text(r).font(AppFont.ui(16)).foregroundStyle(Theme.soft)
                    }
                    Text("Their result is self-reported.").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                }
                .padding(18)

                Spacer()
                CreamButton(title: "Accept") { accept(payload) }
                    .padding(.horizontal, 16)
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

    private func accept(_ payload: ChallengePayload) {
        let u = unit(for: payload.challenge.metric)
        var p = Project(name: payload.challenge.exercise)
        p.look = RepLook(style: .challenge, color: payload.accent, x: 0.056, y: 0.72)
        p.result = RepResult(exercise: payload.challenge.exercise, value: payload.senderResult, unit: u,
                             senderName: payload.senderName ?? "Friend", senderValue: payload.senderResult,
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
                    app.pickPurpose = .attempt(projectID)
                    app.camera = true
                }
                OutlineButton(title: "Choose from library", systemImage: "photo.on.rectangle") {
                    app.startNewVideo(purpose: .attempt(projectID))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .bareScreen()
    }
}
