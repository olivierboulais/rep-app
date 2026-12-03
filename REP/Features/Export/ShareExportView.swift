import SwiftUI
import AVKit
import UIKit

/// First-video export: renders with the default settings, then opens the
/// iOS share sheet. Save to Photos is a secondary action and is the only
/// thing that asks for Photos access. Cancelling or failing keeps the draft.
struct ShareExportView: View {
    let project: Project
    /// Called with true when the person is finished and wants to leave the preview.
    var onClose: (_ finished: Bool) -> Void

    @Environment(ProjectStore.self) private var store
    @State private var service = ExportService()
    @State private var player: AVPlayer?
    @State private var shareURL: ShareItem?
    @State private var didAutoShare = false
    @State private var note: String?
    @State private var isSaving = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch service.state {
            case .idle, .exporting:
                rendering
            case .finished(let url):
                finished(url)
            case .failed(let message):
                failed(message)
            }
        }
        .task {
            if case .idle = service.state { await service.export(project, media: store.media) }
        }
        .onChange(of: service.state) { _, state in
            if case .finished(let url) = state, !didAutoShare {
                didAutoShare = true
                shareURL = ShareItem(url: url)
            }
        }
        .sheet(item: $shareURL) { item in
            ActivityView(items: [item.url])
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
    }

    private var progress: Double {
        if case .exporting(let p) = service.state { return p }
        return 0
    }

    private var rendering: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Making your video").font(AppFont.title(28))
            ProgressView(value: progress)
                .tint(Theme.lime)
                .frame(maxWidth: 240)
            Text("\(Int(progress * 100))%").font(AppFont.number(20)).foregroundStyle(Theme.textSecondary)
            Spacer()
            PillButton(title: "Cancel", kind: .secondary) {
                service.cancel()
                onClose(false)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private func finished(_ url: URL) -> some View {
        VStack(spacing: 14) {
            HStack {
                IconCircleButton(systemImage: "chevron.left", accessibilityLabel: "Back to preview") { onClose(false) }
                Spacer()
                Button("Done") { onClose(true) }
                    .font(AppFont.label(14)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 44).background(Theme.card, in: Capsule())
            }

            VideoPlayer(player: player)
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .onAppear {
                    player = AVPlayer(url: url)
                    player?.play()
                }

            if let note {
                Text(note).font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
            }

            PillButton(title: "Share", systemImage: "square.and.arrow.up") { shareURL = ShareItem(url: url) }
            PillButton(title: isSaving ? "Saving…" : "Save to Photos", systemImage: "square.and.arrow.down", kind: .secondary) {
                guard !isSaving else { return }
                isSaving = true
                Task {
                    defer { isSaving = false }
                    do {
                        try await ExportService.saveToPhotos(url)
                        note = "Saved to Photos."
                    } catch {
                        note = error.localizedDescription
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Text("Export didn't finish").font(AppFont.title(26))
            Text(message).font(AppFont.body()).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            Text("Your draft is safe.").font(AppFont.caption(13)).foregroundStyle(Theme.textSecondary)
            Spacer()
            PillButton(title: "Try again") { Task { await service.export(project, media: store.media) } }
            PillButton(title: "Back to preview", kind: .secondary) { onClose(false) }
        }
        .padding(16)
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The iOS share sheet.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
