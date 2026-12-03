import SwiftUI

@main
struct REPApp: App {
    @State private var store = ProjectStore()
    @State private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Theme.lime)
                .task {
                    openLaunchScreen()
                }
                .onOpenURL { url in
                    // Challenge links. Untrusted input: decoded and validated by the codec.
                    if let payload = try? ChallengeLinkCodec.decode(url) {
                        store.incomingChallenge = payload
                    }
                }
        }
    }
}

extension REPApp {
    /// Lets automated screenshots open a given screen:
    /// `simctl launch <device> <bundle> -REPScreen editor`.
    @MainActor
    func openLaunchScreen() {
        switch UserDefaults.standard.string(forKey: "REPScreen") {
        case "challenges": router.tab = .challenges
        case "create", "import": router.startCreate()
        case "editor": router.editingProjectID = store.recentProjects.first { $0.quick == nil }?.id
        case "preview-sample", "share-sample":
            Task {
                if let project = try? await store.createSampleDraft() { router.quickDraftID = project.id }
            }
        case "received": store.incomingChallenge = store.waitingChallenge ?? ChallengePayload.demo
        case "first-time": store.clearAll()
        case "demo": Task { await store.loadDemoContent() }
        default: break
        }
    }
}

/// App-level navigation state.
@MainActor
@Observable
final class AppRouter {
    enum Tab { case home, challenges }

    var tab: Tab = .home
    /// Non-nil while the create flow is open.
    var createContext: CreateContext?
    /// Project open in the editor.
    var editingProjectID: UUID?
    /// Project being exported.
    var exportingProjectID: UUID?
    /// Opens the Photos picker for a new video.
    var importRequested = false
    /// Draft open in the first-video preview.
    var quickDraftID: UUID?

    /// A plain new video goes straight to the Photos picker. Challenges and
    /// remixes keep their own flow.
    func startCreate(_ context: CreateContext = CreateContext()) {
        if context.challenge == nil && context.remix == nil {
            importRequested = true
        } else {
            createContext = context
        }
    }

    /// Opens a draft where it was made: the preview for first-video drafts,
    /// Studio for everything else.
    func open(_ project: Project) {
        if project.quick != nil { quickDraftID = project.id } else { editingProjectID = project.id }
    }
}

/// What the create flow starts from: nothing, a challenge, or someone else's challenge to remix.
struct CreateContext: Identifiable {
    let id = UUID()
    var challenge: Challenge? = nil
    var target: Double? = nil
    var remix: ChallengePayload? = nil
}
