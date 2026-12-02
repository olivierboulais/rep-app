import SwiftUI
import AVKit

/// Renders the project, then "It's a wrap." with the finished video as the hero
/// and actions ordered by what was made (design v3 §08).
struct ExportView: View {
    let project: Project
    var onDone: () -> Void = {}

    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var service = ExportService()
    @State private var player: AVPlayer?
    @State private var note: String?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch service.state {
            case .idle, .exporting:
                rendering
            case .finished(let url):
                wrap(url)
            case .failed(let message):
                failed(message)
            }
        }
        .task {
            if case .idle = service.state { await service.export(project, media: store.media) }
        }
    }

    private var rendering: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("Rendering").font(AppFont.title(28))
            ProgressView(value: progress)
                .tint(Theme.lime)
                .frame(maxWidth: 240)
            Text("\(Int(progress * 100))% · 1080p · 30 fps").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
            Spacer()
            PillButton(title: "Cancel", kind: .secondary) {
                service.cancel()
                dismiss()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private var progress: Double {
        if case .exporting(let p) = service.state { return p }
        return 0
    }

    private func wrap(_ url: URL) -> some View {
        VStack(spacing: 16) {
            HStack {
                IconCircleButton(systemImage: "chevron.left", accessibilityLabel: "Back") { dismiss() }
                Spacer()
                Text("1080p · saved in REP").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
                Spacer()
                Button("Done") { dismiss(); onDone() }
                    .font(AppFont.label(14)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 44).background(Theme.card, in: Capsule())
            }

            VideoPlayer(player: player)
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(color: Theme.lime.opacity(0.12), radius: 30, y: 12)
                .onAppear {
                    player = AVPlayer(url: url)
                    player?.play()
                }

            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    .frame(width: 28, height: 28).background(Theme.lime, in: Circle())
                Text("It's a wrap.").font(AppFont.title(32))
            }
            if let note { Text(note).font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary) }

            Spacer(minLength: 0)

            primaryShare(url)

            HStack(spacing: 0) {
                action("square.and.arrow.down", "Save to Photos") {
                    Task {
                        do { try await ExportService.saveToPhotos(url); note = "Saved to Photos." }
                        catch { note = error.localizedDescription }
                    }
                }
                action("square.grid.2x2", "Save as template") {
                    store.saveTemplate(from: project, name: project.name)
                    note = "Saved as a template."
                }
                action("plus", "New video") {
                    dismiss(); onDone()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.startCreate() }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Challenge videos lead with the invite; other videos lead with sharing.
    @ViewBuilder
    private func primaryShare(_ url: URL) -> some View {
        if let context = project.challenge, let link = challengeLink(context) {
            let title = context.isResponse ? "Send it back\(context.senderName.map { " to \($0)" } ?? "")" : "Challenge a friend"
            ShareLink(item: url, message: Text("Your turn. \(link.absoluteString)")) {
                Text(title).font(AppFont.label(16)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity).frame(height: 56).background(Theme.lime, in: Capsule())
            }
            ShareLink(item: url) {
                Text("Just share the video").font(AppFont.label(15)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 48).background(Theme.card, in: Capsule())
            }
        } else {
            ShareLink(item: url) {
                Text("Share video").font(AppFont.label(16)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity).frame(height: 56).background(Theme.lime, in: Capsule())
            }
        }
    }

    private func challengeLink(_ context: ChallengeContext) -> URL? {
        let payload = ChallengePayload(challenge: context.challenge,
                                       senderName: nil, // add a display name setting later; never sent without consent
                                       senderResult: context.myResult ?? 0,
                                       collection: project.collection,
                                       accent: project.accent,
                                       layers: project.layers.map { var l = $0; l.data.repMarks = []; return l },
                                       createdAt: Date())
        return try? ChallengeLinkCodec.url(for: payload)
    }

    private func action(_ icon: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(Theme.card, in: Circle())
                Text(title).font(AppFont.caption(12)).foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Text("Export didn't finish").font(AppFont.title(26))
            Text(message).font(AppFont.body()).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            Spacer()
            PillButton(title: "Try again") { Task { await service.export(project, media: store.media) } }
            PillButton(title: "Close", kind: .secondary) { dismiss() }
        }
        .padding(16)
    }
}
