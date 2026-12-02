import SwiftUI

/// Home (design v3): create first, then a waiting challenge, latest record,
/// and recent clips. A first-time version shows when there is nothing yet.
struct HomeView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollView {
            if store.projects.isEmpty {
                firstTime
            } else {
                returning
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, 110, for: .scrollContent)
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: Returning user

    private var returning: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Make today count.").font(AppFont.title(28))
                Spacer()
            }
            .padding(.horizontal, 4)

            heroCard

            if let incoming = store.incomingChallenge {
                challengeRow(incoming)
            }

            if let record = store.latestRecord {
                Divider().overlay(Theme.card)
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(record.challenge.title) · new record").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(WidgetEvaluator.number(record.result)) \(record.challenge.metric.unitLabel)").font(AppFont.number(32))
                            if let gain = record.gain, gain > 0 {
                                Text("+\(WidgetEvaluator.number(gain))").font(AppFont.label(16)).foregroundStyle(Theme.lime)
                            }
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 4)
            }

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(store.recentProjects) { project in
                        Button { router.editingProjectID = project.id } label: {
                            ClipThumbnail(url: project.media.map { store.media.url(for: $0.fileName) })
                                .frame(width: 96, height: 128)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .accessibilityLabel("Open \(project.name)")
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var heroCard: some View {
        Button { router.startCreate() } label: {
            ZStack(alignment: .bottom) {
                if let last = store.recentProjects.first {
                    ClipThumbnail(url: last.media.map { store.media.url(for: $0.fileName) })
                    OverlayCanvas(scene: OverlayScene(project: last), time: last.media?.duration ?? 0)
                } else {
                    FootageFrame()
                }
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                    Text("New video").font(AppFont.label(16))
                }
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Theme.lime, in: Capsule())
                .padding(16)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 32))
        }
        .buttonStyle(PressStyle())
    }

    private func challengeRow(_ payload: ChallengePayload) -> some View {
        Button { store.incomingChallenge = payload } label: {
            HStack(spacing: 14) {
                GraphicPreview(scene: OverlayScene(layers: payload.layers, collection: payload.collection,
                                                   accent: payload.accent, duration: 0), time: 1_000)
                    .frame(width: 64, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(payload.senderName ?? "A friend") challenged you").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
                    Text("\(WidgetEvaluator.number(payload.senderResult)) \(payload.challenge.exercise.lowercased()). Your turn.")
                        .font(AppFont.label(18)).foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(Theme.lime)
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: First time

    private var firstTime: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("REP").font(AppFont.label(15)).padding(.horizontal, 4)
            ZStack(alignment: .bottomLeading) {
                FootageFrame(label: "your clip goes here")
                OverlayCanvas(scene: Self.sampleScene, time: 1)
                Text("Make your training look as good as it feels.")
                    .font(AppFont.title(26))
                    .padding(20)
            }
            .frame(height: 420)
            .clipShape(RoundedRectangle(cornerRadius: 32))

            PillButton(title: "Make your first video") { router.startCreate() }

            Button {
                router.tab = .challenges
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "flag").foregroundStyle(Theme.lime)
                        .frame(width: 52, height: 52).background(Theme.card, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No clip yet? Try a challenge").font(AppFont.label(16))
                        Text("\(Challenge.featured.title) · this week").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(.white)
            }

            Text("No account needed. Everything stays on your phone.")
                .font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private static let sampleScene: OverlayScene = {
        var counter = WidgetLayer(kind: .repCounter)
        counter.data.manualValue = 100
        counter.data.label = "SQUAT"
        counter.data.target = nil
        counter.transform.center = NormPoint(x: 0.34, y: 0.42)
        counter.transform.scale = 1.2
        return OverlayScene(layers: [counter], collection: .editorial, accent: .lime, duration: 1)
    }()
}
