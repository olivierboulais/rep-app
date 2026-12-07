import SwiftUI
import AuthenticationServices

/// Sign up or sign in: with Apple, or with a 6-digit code by email.
/// Used before taking on a friend's challenge, and in the intro.
struct SignInPanel: View {
    var title = "Sign up to take it on"
    var subtitle = "Your result and video go to the people in this challenge, and theirs come to you."
    let done: () -> Void

    @Environment(Session.self) private var session
    @State private var nonce = Backend.makeNonce()
    @State private var usingEmail = false
    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false
    @State private var working = false
    @State private var error: String?
    private var backend: Backend { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(AppFont.ui(30, .light))
            Text(subtitle).font(AppFont.ui(16)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)

            if !usingEmail {
                SignInWithAppleButton(.continue) { req in
                    nonce = Backend.makeNonce()
                    req.requestedScopes = [.fullName, .email]
                    req.nonce = nonce.hashed
                } onCompletion: { result in
                    Task { await finishApple(result) }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 54)
                .clipShape(Capsule())
                OutlineButton(title: "Continue with email", systemImage: "envelope") { usingEmail = true }
            } else if !codeSent {
                TextField("", text: $email, prompt: Text("you@example.com").foregroundStyle(Theme.secondary))
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(AppFont.ui(20)).padding(.vertical, 12).overlay(alignment: .bottom) { Rule() }
                CreamButton(title: working ? "Sending…" : "Send code") { Task { await sendCode() } }
                    .disabled(!validEmail || working).opacity(validEmail ? 1 : 0.4)
                Button("Use Apple instead") { usingEmail = false }
                    .font(AppFont.ui(15)).foregroundStyle(Theme.secondary).buttonStyle(.plain).frame(maxWidth: .infinity)
            } else {
                Text("Enter the code we sent to \(email).").font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                TextField("", text: $code, prompt: Text("000000").foregroundStyle(Theme.secondary))
                    .textContentType(.oneTimeCode).keyboardType(.numberPad)
                    .font(AppFont.mono(32, light: true)).padding(.vertical, 10).overlay(alignment: .bottom) { Rule() }
                    .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)) }
                CreamButton(title: working ? "Checking…" : "Continue") { Task { await verify() } }
                    .disabled(code.count != 6 || working).opacity(code.count == 6 ? 1 : 0.4)
                Button("Send a new code") { Task { await sendCode() } }
                    .font(AppFont.ui(15)).foregroundStyle(Theme.secondary).buttonStyle(.plain).frame(maxWidth: .infinity)
            }

            if let error {
                Text(error).font(AppFont.ui(14)).foregroundStyle(Theme.record).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var validEmail: Bool {
        let parts = email.split(separator: "@")
        return parts.count == 2 && parts[1].contains(".")
    }

    private func finishApple(_ result: Result<ASAuthorization, Error>) async {
        error = nil
        switch result {
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
                error = "Apple didn't send a sign-in. Try again."; return
            }
            working = true
            defer { working = false }
            do {
                try await backend.signInWithApple(idToken: token, nonce: nonce.raw)
                if session.name.isEmpty, let given = cred.fullName?.givenName { session.name = given }
                if let mail = cred.email { session.email = mail }
                session.account = "apple"
                await backend.saveName(session.name)
                done()
            } catch {
                self.error = error.localizedDescription
            }
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = e.localizedDescription }
        }
    }

    private func sendCode() async {
        error = nil
        working = true
        defer { working = false }
        do {
            try await backend.sendEmailCode(email.trimmingCharacters(in: .whitespaces).lowercased())
            codeSent = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func verify() async {
        error = nil
        working = true
        defer { working = false }
        do {
            try await backend.verifyEmailCode(email.trimmingCharacters(in: .whitespaces).lowercased(), code: code)
            session.email = email
            session.account = "email"
            await backend.saveName(session.name)
            done()
        } catch {
            self.error = "That code didn't work. Check it, or send a new one."
        }
    }
}

/// The same, as a sheet.
struct SignInSheet: View {
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetChrome {
            SignInPanel { dismiss(); done() }
        }
        .presentationDetents([.medium, .large])
    }
}
