import SwiftUI

import PhotosUI

struct RootView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var pickerItem: PhotosPickerItem?
    @State private var isImporting = false
    @State private var importError: String?

    var body: some View {
        @Bindable var router = router

        ZStack(alignment: .bottom) {
            Theme.background.ignoresSafeArea()

            Group {
                switch router.tab {
                case .home: NavigationStack { HomeView() }
                case .challenges: NavigationStack { ChallengesView() }
                }
            }

            TabPill()
                .padding(.bottom, 8)

            if isImporting {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(Theme.lime)
                        Text("Importing…").font(AppFont.label(15))
                    }
                    .padding(28).background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
                }
            }
        }
        .photosPicker(isPresented: $router.importRequested, selection: $pickerItem,
                      matching: .videos, preferredItemEncoding: .current)
        .onChange(of: pickerItem) { _, item in importPicked(item) }
        .alert("Couldn't import that clip", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .fullScreenCover(item: Binding(
            get: { router.quickDraftID.map(IdentifiedID.init) },
            set: { router.quickDraftID = $0?.id }
        )) { item in
            QuickPreviewView(projectID: item.id)
        }
        .fullScreenCover(item: $router.createContext) { context in
            CreateFlowView(context: context)
        }
        .fullScreenCover(item: Binding(
            get: { router.editingProjectID.map(IdentifiedID.init) },
            set: { router.editingProjectID = $0?.id }
        )) { item in
            if let project = store.project(id: item.id) {
                EditorView(project: project, store: store)
            }
        }
        .fullScreenCover(item: Binding(
            get: { store.incomingChallenge.map(IdentifiedPayload.init) },
            set: { store.incomingChallenge = $0?.payload }
        )) { item in
            ReceivedChallengeView(payload: item.payload)
        }
    }
}

extension RootView {
    /// Copies the picked video in and opens it in the preview. Cancelling the
    /// picker creates nothing.
    private func importPicked(_ item: PhotosPickerItem?) {
        guard let item else { return }
        pickerItem = nil
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                    importError = "That item isn't a video."
                    return
                }
                let asset = try await store.media.adopt(movie.url)
                try? FileManager.default.removeItem(at: movie.url)
                let project = QuickDraft.newProject(asset: asset)
                store.save(project)
                router.quickDraftID = project.id
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

struct IdentifiedID: Identifiable { let id: UUID }
struct IdentifiedPayload: Identifiable {
    let payload: ChallengePayload
    var id: Date { payload.createdAt }
}

/// Floating pill tab bar: Home · Create · Challenges.
struct TabPill: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 6) {
            tabButton(.home, icon: "house", label: "Home")
            Button { router.startCreate() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 72, height: 56)
                    .background(Theme.lime, in: Capsule())
            }
            .accessibilityLabel("Create a video")
            tabButton(.challenges, icon: "flag", label: "Challenges")
        }
        .padding(6)
        .background(Theme.deepest, in: Capsule())
        .overlay(Capsule().stroke(Theme.card, lineWidth: 1))
    }

    private func tabButton(_ tab: AppRouter.Tab, icon: String, label: String) -> some View {
        let selected = router.tab == tab
        return Button { router.tab = tab } label: {
            Image(systemName: selected ? icon + ".fill" : icon)
                .font(.system(size: 20))
                .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                .frame(width: 56, height: 56)
                .background(selected ? Theme.card : Color.clear, in: Circle())
        }
        .accessibilityLabel(label)
    }
}
