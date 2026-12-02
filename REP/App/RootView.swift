import SwiftUI

struct RootView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppRouter.self) private var router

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
