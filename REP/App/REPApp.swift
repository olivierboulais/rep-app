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
                .onOpenURL { url in
                    // Challenge links. Untrusted input: decoded and validated by the codec.
                    if let payload = try? ChallengeLinkCodec.decode(url) {
                        store.incomingChallenge = payload
                    }
                }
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

    func startCreate(_ context: CreateContext = CreateContext()) { createContext = context }
}

/// What the create flow starts from: nothing, a challenge, or someone else's challenge to remix.
struct CreateContext: Identifiable {
    let id = UUID()
    var challenge: Challenge? = nil
    var target: Double? = nil
    var remix: ChallengePayload? = nil
}
