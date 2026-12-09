import SwiftUI

@main
struct REPApp: App {
    @State private var store = ProjectStore()
    @State private var app = AppModel()
    @State private var session = Session()
    @State private var shelf = TemplateShelf()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(app)
                .environment(session)
                .environment(shelf)
                .preferredColorScheme(.dark)
                .tint(Theme.cream)
                .task { await ScreenshotSetup.apply(store: store, app: app, session: session, shelf: shelf) }
                .task {
                    Pro.shared.start()
                    await Pro.shared.identify(Backend.shared.userID)
                }
                .onChange(of: app.phase) { _, phase in
                    guard phase == .main else { return }
                    if store.incomingChallenge != nil {
                        // Came for a friend's challenge: straight to it. Pro is offered after their first video.
                        UserDefaults.standard.set(true, forKey: "rep.joinedByChallenge")
                        app.push(.received)
                    } else if !UserDefaults.standard.bool(forKey: "rep.sawWelcomePaywall"),
                              UserDefaults.standard.string(forKey: "REPScreen") == nil, Pro.shared.isAvailable {
                        // Came looking for REP: offer Pro once, with a free week. "Not now" is always there.
                        UserDefaults.standard.set(true, forKey: "rep.sawWelcomePaywall")
                        app.offerPro(.onboarding)
                    }
                }
                .onOpenURL { url in
                    // Challenge links are untrusted: decoded and validated by the codec.
                    if let payload = try? ChallengeLinkCodec.decode(url) {
                        store.incomingChallenge = payload
                        if app.phase == .main { app.push(.received) }
                    }
                }
        }
    }
}

/// Lets CI screenshots open a given screen:
/// `simctl launch <device> <bundle> -REPScreen studio`.
@MainActor
enum ScreenshotSetup {
    static func apply(store: ProjectStore, app: AppModel, session: Session, shelf: TemplateShelf) async {
        guard let screen = UserDefaults.standard.string(forKey: "REPScreen") else { return }
        func signIn() {
            session.account = "apple"
            session.name = "Olivier"
            session.onboarded = true
            app.phase = .main
        }
        switch screen {
        case "splash": break
        case "intro": app.phase = .intro
        case "home-first":
            store.clearAll(); signIn()
        case "make", "make-library":
            // Runs the whole Make video path on a fresh clip, as a person would.
            signIn()
            guard let a = try? await store.copyBundledClip("sample-ropes") else { return }
            let p = store.newVideo(asset: a, result: RepResult(exercise: "Battle ropes", value: 30, unit: .sec))
            app.push(.studio(p.id))
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            app.push(.preview(p.id))
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            app.push(.making(p.id))
        case "home", "studio", "studio2", "studio3", "preview", "ready", "watch", "templates", "drafts", "search":
            signIn()
            if store.published.isEmpty { await DemoLibrary.make(store: store) }
            guard let p = store.published.first else { return }
            switch screen {
            case "studio": app.push(.studio(p.id))
            case "studio2", "studio3":
                app.studioStartStep = screen == "studio2" ? 2 : 3
                app.push(.studio(p.id))
            case "preview": app.push(.preview(p.id))
            case "ready": app.push(.ready(p.id))
            case "watch": app.push(.watch(p.id))
            case "templates":
                shelf.save(name: "Battle ropes · Ring", look: RepLook(style: .ring, color: RepLook.palette[1].color, x: 0.6, y: 0.08))
                app.push(.templates)
            case "drafts": app.push(.drafts)
            case "search": app.push(.search)
            default: break
            }
        case "challenges": signIn(); app.tab = .challenges
        case "challenge": signIn(); app.tab = .challenges; app.push(.challenge("dead-hang"))
        case "received":
            signIn(); store.incomingChallenge = ChallengePayload.demo; app.push(.received)
        case "paywall":
            signIn(); app.paywall = .onboarding
        default: break
        }
    }
}

/// A couple of finished videos on the bundled sample, so a fresh install
/// used for screenshots has something to show. Never added for real users.
@MainActor
enum DemoLibrary {
    static func make(store: ProjectStore) async {
        guard let a = try? await store.copyBundledClip("sample-ropes") else { return }
        var p = store.newVideo(asset: a, result: RepResult(exercise: "Battle ropes", value: 9, unit: .sec, activeStart: 2.4, activeEnd: 11.6, confirmed: true))
        p.publishedAt = Date()
        store.save(p)
    }
}
