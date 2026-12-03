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
                ProfileMenu()
            }
            .padding(.horizontal, 4)

            heroCard

            sampleRow

            VStack(alignment: .leading, spacing: 10) {
                Text("Your drafts").font(AppFont.label(15)).padding(.horizontal, 4)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(store.recentProjects) { project in
                            Button { router.open(project) } label: {
                                ZStack(alignment: .bottomLeading) {
                                    ClipThumbnail(url: project.media.map { store.media.url(for: $0.fileName) })
                                    if let display = Self.headline(for: project) {
                                        StatLockup(display: display, size: 30).padding(8)
                                    }
                                }
                                .frame(width: 96, height: 128)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .accessibilityLabel("Open \(project.name)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }

            if let waiting = store.waitingChallenge {
                challengeRow(waiting)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    /// Secondary action: a bundled clip with numbers that match it.
    private var sampleRow: some View {
        Button { trySample() } label: {
            HStack(spacing: 14) {
                Image(systemName: "play.rectangle").foregroundStyle(Theme.lime)
                    .frame(width: 52, height: 52).background(Theme.card, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Try a sample").font(AppFont.label(16))
                    Text("Push-ups · 16 s clip, no footage needed").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary)
            }
            .foregroundStyle(.white)
        }
        .accessibilityHint("Opens a sample clip in the preview")
    }

    private func trySample() {
        Task {
            if let project = try? await store.createSampleDraft() { router.quickDraftID = project.id }
        }
    }

    private var heroCard: some View {
        ZStack(alignment: .bottomLeading) {
            if let last = store.recentProjects.first {
                Button { router.open(last) } label: {
                    ZStack(alignment: .bottomLeading) {
                        ClipThumbnail(url: last.media.map { store.media.url(for: $0.fileName) })
                            .overlay(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom))
                        Text("YOUR LAST CLIP").font(AppFont.caption(10)).foregroundStyle(Color(hex: 0x7A7B82))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(20)
                        if let display = Self.headline(for: last) {
                            StatLockup(display: display, size: 120)
                                .padding(.leading, 20).padding(.bottom, 96)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(last.name)")
            } else {
                FootageFrame()
            }
            PillButton(title: "Import video", systemImage: "plus") { router.startCreate() }
                .padding(16)
        }
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 32))
    }

    private func challengeRow(_ payload: ChallengePayload) -> some View {
        Button { store.incomingChallenge = payload } label: {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    Theme.frame
                    StatLockup(display: WidgetDisplay(primary: WidgetEvaluator.number(payload.senderResult),
                                                      secondary: nil, label: "", progress: nil), size: 30)
                        .padding(6)
                }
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

    /// The main number of a project at the end of its clip (e.g. 10/12 REPS).
    static func headline(for project: Project) -> WidgetDisplay? {
        let time = project.media?.duration ?? 0
        guard let layer = project.sortedLayers.first(where: { [.repCounter, .weight, .stopwatch, .countdown, .challengeCard].contains($0.kind) })
        else { return nil }
        var display = WidgetEvaluator.display(for: layer, at: time, mediaDuration: time)
        if layer.kind == .stopwatch {
            // A finished hold reads better as seconds than as a clock.
            display.primary = WidgetEvaluator.number(time.rounded(.down))
            display.secondary = "S"
        }
        return display
    }

    // MARK: First time

    private var firstTime: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("REP").font(AppFont.label(15))
                Spacer()
                ProfileMenu()
            }
            .padding(.horizontal, 4)
            ZStack(alignment: .bottomLeading) {
                FootageFrame()
                Text("EXAMPLE: SOMEONE'S RENEGADE ROWS").font(AppFont.caption(10)).foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(20)
                VStack(alignment: .leading, spacing: 28) {
                    StatLockup(display: WidgetDisplay(primary: "12", secondary: "REPS", label: "RENEGADE ROW", progress: nil), size: 120)
                    Text("Make your training look as good as it feels.")
                        .font(AppFont.title(26))
                }
                .padding(20)
            }
            .frame(height: 420)
            .clipShape(RoundedRectangle(cornerRadius: 32))

            PillButton(title: "Import video", systemImage: "plus") { router.startCreate() }

            sampleRow

            Text("No account needed. Everything stays on your phone.")
                .font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

/// The big-number lockup from the design, drawn with SwiftUI for cards and
/// thumbnails: number N, then a column with target/unit (0.22N) over the
/// label (0.16N), bottom-aligned. Same proportions as the Editorial graphic.
struct StatLockup: View {
    let display: WidgetDisplay
    var size: CGFloat = 120
    var color: Color = Theme.lime

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: size * 0.06) {
            Text(display.primary)
                .font(.custom("BebasNeue-Regular", size: size).monospacedDigit())
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
            let hasColumn = display.secondary != nil || !display.label.isEmpty
            if hasColumn {
                VStack(alignment: .leading, spacing: size * 0.02) {
                    if let secondary = display.secondary {
                        Text(secondary).font(.custom("BebasNeue-Regular", size: size * 0.22).monospacedDigit())
                    }
                    if !display.label.isEmpty {
                        Text(display.label.uppercased()).font(.custom("BebasNeue-Regular", size: size * 0.16))
                    }
                }
                .foregroundStyle(.white)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The "OB" circle. Holds demo and reset actions while the app is in testing.
struct ProfileMenu: View {
    @Environment(ProjectStore.self) private var store
    @State private var confirmClear = false

    var body: some View {
        Menu {
            Button("Load demo content", systemImage: "sparkles") {
                Task { await store.loadDemoContent() }
            }
            Button("Clear everything", systemImage: "trash", role: .destructive) { confirmClear = true }
        } label: {
            Text("OB").font(AppFont.label(14)).foregroundStyle(Theme.lime)
                .frame(width: 44, height: 44).background(Theme.card, in: Circle())
        }
        .accessibilityLabel("Profile and test options")
        .confirmationDialog("Delete all projects, clips and results on this phone?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear everything", role: .destructive) { store.clearAll() }
        }
    }
}
