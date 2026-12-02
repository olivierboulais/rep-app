import SwiftUI

/// Challenge discovery (design v2/v3).
struct ChallengesView: View {
    @Environment(ProjectStore.self) private var store
    @State private var category: ChallengeCategory?

    private var filtered: [Challenge] {
        Challenge.library.filter { category == nil || $0.category == category }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Challenges").font(AppFont.title(28)).padding(.horizontal, 4)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        Chip(title: "All", isSelected: category == nil) { category = nil }
                        ForEach(ChallengeCategory.allCases, id: \.self) { c in
                            Chip(title: c.title, isSelected: category == c) { category = c }
                        }
                    }
                }
                .scrollIndicators(.hidden)

                NavigationLink(value: Challenge.featured) {
                    ZStack(alignment: .bottomLeading) {
                        FootageFrame()
                        StatLockup(display: lockup(Challenge.featured, value: Challenge.featured.suggestedTarget), size: 88)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(20)
                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("This week").font(AppFont.caption(12)).foregroundStyle(Theme.lime)
                                Text(Challenge.featured.title).font(AppFont.title(26))
                            }
                            Spacer()
                            Text("Start").font(AppFont.label(14)).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 18).frame(height: 44).background(Theme.lime, in: Capsule())
                        }
                        .padding(16)
                    }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                }
                .foregroundStyle(.white)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 16) {
                    ForEach(filtered) { challenge in
                        NavigationLink(value: challenge) {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .bottomLeading) {
                                    FootageFrame()
                                    StatLockup(display: lockup(challenge, value: challenge.suggestedTarget), size: 64)
                                        .padding(14)
                                }
                                .frame(height: 170)
                                .clipShape(RoundedRectangle(cornerRadius: 22))
                                Text(challenge.title).font(AppFont.label(15))
                                Text(subtitle(challenge)).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .foregroundStyle(.white)
                    }
                }

                #if DEBUG
                Button("Preview a received challenge (demo)") { store.incomingChallenge = .demo }
                    .font(AppFont.label(14)).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                #endif
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .contentMargins(.bottom, 110, for: .scrollContent)
        .scrollIndicators(.hidden)
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: Challenge.self) { ChallengeDetailView(challenge: $0) }
    }

    private func subtitle(_ c: Challenge) -> String {
        switch c.metric {
        case .reps: return "Reps · target \(Int(c.suggestedTarget))"
        case .duration: return "Hold · target \(WidgetEvaluator.clock(c.suggestedTarget))"
        case .weight: return "Weight · target \(Int(c.suggestedTarget)) kg"
        }
    }
}

/// Editorial lockup preview for a challenge card.
/// Big-number lockup for a challenge card: target, unit, exercise.
func lockup(_ challenge: Challenge, value: Double) -> WidgetDisplay {
    let unit: String
    switch challenge.metric {
    case .reps: unit = "REPS"
    case .duration: unit = "SEC"
    case .weight: unit = "KG"
    }
    return WidgetDisplay(primary: WidgetEvaluator.number(value), secondary: unit,
                         label: challenge.exercise, progress: nil)
}

func previewScene(_ challenge: Challenge, value: Double) -> OverlayScene {
    var layer = WidgetLayer(kind: .repCounter)
    layer.data.manualValue = value
    layer.data.label = challenge.metric == .reps ? "REPS" : (challenge.metric == .duration ? "SECONDS" : "KG")
    layer.transform.center = NormPoint(x: 0.3, y: 0.75)
    layer.transform.scale = 0.9
    return OverlayScene(layers: [layer], collection: .editorial, accent: .lime, duration: 1)
}

/// Challenge detail: rules, adjustable target, your best, then make the video.
struct ChallengeDetailView: View {
    let challenge: Challenge
    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var target: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .topLeading) {
                FootageFrame()
                StatLockup(display: lockup(challenge, value: target), size: 110)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(20)
                IconCircleButton(systemImage: "chevron.left", accessibilityLabel: "Back", fill: Theme.deepest.opacity(0.6)) { dismiss() }
                    .padding(16)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 32))

            VStack(alignment: .leading, spacing: 8) {
                Text(challenge.title).font(AppFont.title(30))
                ForEach(challenge.rules, id: \.self) { rule in
                    Label(rule, systemImage: "checkmark").font(AppFont.body()).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your target").font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                    Text(format(target)).font(AppFont.number(28))
                }
                Spacer()
                IconCircleButton(systemImage: "minus", accessibilityLabel: "Lower target", size: 48, fill: Theme.raised) { target = max(1, target - step) }
                IconCircleButton(systemImage: "plus", accessibilityLabel: "Raise target", size: 48, fill: Theme.raised) { target += step }
            }
            .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))

            if let best = store.bestResult(for: challenge.id) {
                HStack {
                    Text("Your best").foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(format(best))
                }
                .font(AppFont.body())
                .padding(.horizontal, 6)
            }

            Text("Go at your own pace. Controlled reps beat a max-out.")
                .font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)

            Spacer(minLength: 0)
            PillButton(title: "Choose your clip", systemImage: "photo.on.rectangle") {
                router.startCreate(CreateContext(challenge: challenge, target: target))
            }
            .padding(.bottom, 90)
        }
        .padding(.horizontal, 16)
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if target == 0 { target = challenge.suggestedTarget } }
    }

    private var step: Double { challenge.metric == .duration ? 5 : 1 }

    private func format(_ v: Double) -> String {
        challenge.metric == .duration ? WidgetEvaluator.clock(v) : "\(WidgetEvaluator.number(v)) \(challenge.metric.unitLabel)"
    }
}

/// A challenge from a friend's link: their result is the hero; "Make it yours"
/// keeps their design and rules so you only add your clip and number.
struct ReceivedChallengeView: View {
    let payload: ChallengePayload
    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var target: Double?

    private var options: [Double] {
        let r = payload.senderResult
        return [max(1, (r * 0.6).rounded()), max(1, (r * 0.8).rounded()), r]
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .top) {
                    FootageFrame(label: "their clip stays on their phone")
                    OverlayCanvas(scene: OverlayScene(layers: payload.layers, collection: payload.collection,
                                                      accent: payload.accent, duration: 0), time: 1_000)
                        .aspectRatio(9.0 / 16.0, contentMode: .fit)
                        .background(Theme.frame)
                    HStack {
                        IconCircleButton(systemImage: "xmark", accessibilityLabel: "Close", fill: Theme.deepest.opacity(0.6)) { dismiss() }
                        Spacer()
                        Text("\(payload.senderName ?? "A friend") challenged you").font(AppFont.label(14))
                            .padding(.horizontal, 14).frame(height: 40).background(Theme.deepest.opacity(0.6), in: Capsule())
                        Spacer()
                        Color.clear.frame(width: 44)
                    }
                    .padding(14)
                }
                .frame(height: 420)
                .clipShape(RoundedRectangle(cornerRadius: 28))

                Text("\(payload.challenge.title) · \(WidgetEvaluator.number(payload.senderResult)) \(payload.challenge.metric.unitLabel), self-reported")
                    .font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary).padding(.horizontal, 4)

                Text("Pick a target that's right for you").font(AppFont.label(16)).padding(.horizontal, 4)
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { value in
                        Chip(title: WidgetEvaluator.number(value), isSelected: target == value) { target = value }
                    }
                    Chip(title: "Just finish", isSelected: target == nil) { target = nil }
                }

                Spacer(minLength: 0)
                PillButton(title: "Make it yours", systemImage: "arrow.triangle.2.circlepath") {
                    let context = CreateContext(target: target, remix: payload)
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.startCreate(context) }
                }
                Text("No account needed. You decide later whether to send it back.")
                    .font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .onAppear { target = payload.senderResult }
    }
}

extension ChallengePayload {
    /// Sample used by the debug "Preview a received challenge" button.
    static var demo: ChallengePayload {
        var plate = WidgetLayer(kind: .repCounter)
        plate.data.manualValue = 32
        plate.data.label = "PUSH-UPS"
        plate.transform.center = NormPoint(x: 0.4, y: 0.12)
        var bar = WidgetLayer(kind: .progressBar)
        bar.transform.center = NormPoint(x: 0.5, y: 0.86)
        bar.zIndex = 1
        return ChallengePayload(challenge: Challenge.library[0], senderName: "Olivier", senderResult: 32,
                                collection: .broadcast, accent: .lime, layers: [plate, bar], createdAt: Date())
    }
}
