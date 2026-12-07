import SwiftUI

/// Black screen, wordmark, a thin loader. Shown while the app starts.
struct SplashView: View {
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session
    @State private var sweep = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                REPWordmark(width: 112)
                // A short bar sliding along a hairline track.
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(Theme.bone)
                        .frame(width: 22)
                        .offset(x: sweep ? 64 - 22 : 0)
                }
                .frame(width: 64, height: 2)
                .clipShape(Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("REP is loading")
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { sweep = true }
        }
        .task {
            // CI screenshots set their own phase.
            if UserDefaults.standard.string(forKey: "REPScreen") == "splash" { return }
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if app.phase == .splash {
                withAnimation(.easeOut(duration: 0.3)) {
                    app.phase = (session.signedIn && session.onboarded) ? .main : .intro
                }
            }
        }
    }
}

/// Onboarding → Create account → email → code → name.
struct IntroFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session

    enum Step: Equatable { case pages, account, email(login: Bool), code(login: Bool), name }
    @State private var step: Step = .pages
    @State private var page = 0
    @State private var email = ""
    @State private var code = ""
    @State private var name = ""

    private let pages: [(String, String)] = [
        ("Make your training look as good as it feels.", "Turn any set into a clean video with your numbers on it."),
        ("We count. You confirm.", "REP finds your reps and your working time in the clip. You always get the last word."),
        ("Challenge a friend.", "Send your result. They film theirs. No feeds, no followers."),
    ]

    var body: some View {
        ZStack {
            LoopingVideo(url: BundleMedia.url("intro-bars", "mp4")).ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.35), .black.opacity(0.9)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    REPWordmark(width: 52)
                    HStack {
                        if step != .pages || page > 0 { BackArrow(action: back) }
                        Spacer()
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 48)

                Spacer()
                content
                    .padding(.horizontal, 22)
                    .padding(.bottom, 18)
            }
        }
        .animation(.easeOut(duration: 0.25), value: step)
        .animation(.easeOut(duration: 0.25), value: page)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .pages:
            VStack(alignment: .leading, spacing: 0) {
                Text(pages[page].0).font(AppFont.ui(36, .light)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(pages[page].1).font(AppFont.ui(17)).foregroundStyle(Theme.soft).padding(.top, 14)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        Capsule().fill(i == page ? Theme.text : Theme.text.opacity(0.3)).frame(width: i == page ? 22 : 6, height: 6)
                    }
                }
                .padding(.top, 28).padding(.bottom, 40)
                CreamButton(title: page == pages.count - 1 ? "Get started" : "Next") {
                    if page < pages.count - 1 { page += 1 } else { step = .account }
                }
            }
            .id(page)
            .transition(.opacity)

        case .account where Backend.shared.isAvailable:
            SignInPanel(title: "Create your account",
                        subtitle: "Make videos, send challenges and see your friends' results.") {
                finishAccount(session.account ?? "apple")
            }

        case .account:
            VStack(alignment: .leading, spacing: 12) {
                Text("Create your account").font(AppFont.ui(34, .light)).foregroundStyle(Theme.text)
                Text("Your videos stay on your phone until you share a challenge.").font(AppFont.ui(17)).foregroundStyle(Theme.soft).padding(.bottom, 26)
                CreamButton(title: "Continue with Apple", systemImage: "apple.logo") { finishAccount("apple") }
                OutlineButton(title: "Continue with email", systemImage: "envelope") { step = .email(login: false) }
                HStack(spacing: 4) {
                    Text("Already have an account?").foregroundStyle(Theme.secondary)
                    Button("Log in") { step = .email(login: true) }.foregroundStyle(Theme.text).buttonStyle(.plain)
                }
                .font(AppFont.ui(15))
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
            }

        case .email(let login):
            VStack(alignment: .leading, spacing: 14) {
                Text(login ? "Welcome back" : "What's your email?").font(AppFont.ui(34, .light))
                Text("We'll send you a 6-digit code.").font(AppFont.ui(17)).foregroundStyle(Theme.soft)
                TextField("", text: $email, prompt: Text("you@example.com").foregroundStyle(Theme.secondary))
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(AppFont.ui(20))
                    .padding(.vertical, 14)
                    .overlay(alignment: .bottom) { Rule() }
                    .padding(.bottom, 18)
                CreamButton(title: "Send code") { step = .code(login: login) }
                    .disabled(!validEmail).opacity(validEmail ? 1 : 0.4)
            }

        case .code(let login):
            VStack(alignment: .leading, spacing: 14) {
                Text("Check your inbox").font(AppFont.ui(34, .light))
                Text("Enter the code we sent to \(email).").font(AppFont.ui(17)).foregroundStyle(Theme.soft)
                TextField("", text: $code, prompt: Text("000000").foregroundStyle(Theme.secondary))
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .font(AppFont.mono(34, light: true))
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Rule() }
                    .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)) }
                    .padding(.bottom, 18)
                CreamButton(title: "Continue") {
                    session.email = email
                    if login && !session.name.isEmpty { finishAccount("email") } else { session.account = "email"; step = .name }
                }
                .disabled(code.count != 6).opacity(code.count == 6 ? 1 : 0.4)
                Button("Resend code") { app.say("Code sent again") }
                    .font(AppFont.ui(15)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
            }

        case .name:
            VStack(alignment: .leading, spacing: 14) {
                Text("What should we call you?").font(AppFont.ui(34, .light))
                Text("Shown on challenges you send.").font(AppFont.ui(17)).foregroundStyle(Theme.soft)
                TextField("", text: $name, prompt: Text("First name").foregroundStyle(Theme.secondary))
                    .textContentType(.givenName)
                    .font(AppFont.ui(22))
                    .padding(.vertical, 14)
                    .overlay(alignment: .bottom) { Rule() }
                    .onChange(of: name) { _, v in if v.count > 24 { name = String(v.prefix(24)) } }
                    .padding(.bottom, 18)
                CreamButton(title: "Start") {
                    session.name = name.trimmingCharacters(in: .whitespaces)
                    session.account = session.account ?? "email"
                    session.onboarded = true
                    app.phase = .main
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
            }
        }
    }

    private var validEmail: Bool {
        let parts = email.split(separator: "@")
        return parts.count == 2 && parts[1].contains(".")
    }

    /// Sign-in is local for now; there's no account server yet.
    private func finishAccount(_ kind: String) {
        session.account = kind
        if session.name.isEmpty {
            step = .name
        } else {
            session.onboarded = true
            app.phase = .main
        }
    }

    private func back() {
        switch step {
        case .pages: if page > 0 { page -= 1 }
        case .account: step = .pages
        case .email: step = .account
        case .code(let login): step = .email(login: login)
        case .name: step = .account
        }
    }
}
