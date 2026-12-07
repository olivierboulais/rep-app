import Foundation
import AVFoundation
import CryptoKit
import Security

/// REP's server (Supabase): accounts, shared challenges, scores and challenge
/// videos. Spoken to over its plain web API, so the app needs no extra libraries.
///
/// The server address and public key come from the build (Info.plist ←
/// SUPABASE_URL / SUPABASE_ANON_KEY). Without them, everything here is off and
/// challenges work through links only, as before.
@MainActor
@Observable
final class Backend {
    static let shared = Backend()

    struct Config: Sendable { let url: URL; let key: String }
    nonisolated static let config: Config? = {
        guard let u = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String,
              let k = Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String,
              u.hasPrefix("https://"), let url = URL(string: u), k.count > 20, !k.contains("$(") else { return nil }
        return Config(url: url, key: k)
    }()
    var isAvailable: Bool { Self.config != nil }

    struct Auth: Codable, Equatable {
        var access: String
        var refresh: String
        var expires: Date
        var userID: String
        var anonymous: Bool
    }

    private(set) var auth: Auth? { didSet { Keychain.save(auth) } }
    /// Signed in with a real account (not a guest).
    var isSignedIn: Bool { auth.map { !$0.anonymous } ?? false }
    var userID: String? { auth?.userID }

    enum Failure: LocalizedError {
        case off, server(Int, String), signedOut
        var errorDescription: String? {
            switch self {
            case .off: return "Sharing isn't set up in this build."
            case .signedOut: return "Please sign in again."
            case .server(let code, let text): return code == 0 ? text : "The server said no (\(code)). \(text)"
            }
        }
    }

    init() { auth = Keychain.load() }

    // MARK: Accounts

    /// A guest account, so you can send a challenge without signing up.
    func ensureSession() async throws {
        guard isAvailable else { throw Failure.off }
        if auth != nil { _ = try await accessToken(); return }
        let data = try await call("auth/v1/signup", body: [String: String](), token: nil)
        auth = try Self.parseAuth(data)
    }

    /// Sign in with Apple. A guest's challenges move to the account.
    func signInWithApple(idToken: String, nonce: String) async throws {
        try await signIn(grant: "id_token", body: ["provider": "apple", "id_token": idToken, "nonce": nonce])
    }

    /// Sends a 6-digit code to the email (creates the account if needed).
    func sendEmailCode(_ email: String) async throws {
        guard isAvailable else { throw Failure.off }
        _ = try await call("auth/v1/otp", body: ["email": email, "create_user": true] as [String: Any], token: nil)
    }

    func verifyEmailCode(_ email: String, code: String) async throws {
        let claim = await startClaim()
        let data = try await call("auth/v1/verify", body: ["type": "email", "email": email, "token": code], token: nil)
        auth = try Self.parseAuth(data)
        if let claim { try? await rpc("finish_claim", ["c": claim]) }
    }

    private func signIn(grant: String, body: [String: Any]) async throws {
        guard isAvailable else { throw Failure.off }
        let claim = await startClaim()
        let data = try await call("auth/v1/token?grant_type=\(grant)", body: body, token: nil)
        auth = try Self.parseAuth(data)
        if let claim { try? await rpc("finish_claim", ["c": claim]) }
    }

    /// A guest gets a one-time code before signing in, so their challenges can follow them.
    private func startClaim() async -> String? {
        guard let a = auth, a.anonymous else { return nil }
        guard let data = try? await call("rest/v1/rpc/start_claim", body: [String: String](), token: try? await accessToken()) else { return nil }
        return try? JSONDecoder().decode(String.self, from: data)
    }

    func signOut() async {
        if let t = try? await accessToken() { _ = try? await call("auth/v1/logout", body: [String: String](), token: t) }
        auth = nil
    }

    /// Removes your videos, results, challenges and the account itself from the server.
    func deleteAccount() async throws {
        guard auth != nil else { return }
        if let mine = try? await myVideoPaths(), !mine.isEmpty {
            _ = try? await request("storage/v1/object/videos", method: "DELETE", json: ["prefixes": mine])
        }
        try await rpc("delete_me", [:])
        auth = nil
    }

    func saveName(_ name: String) async {
        guard let id = userID, !name.isEmpty else { return }
        _ = try? await request("rest/v1/profiles", method: "POST", json: [["id": id, "name": String(name.prefix(40))]],
                               headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }

    // MARK: Challenges

    struct Entry: Decodable, Hashable {
        let id: String
        let challenge_id: String
        let user_id: String
        let name: String
        let result: Double
        let video_path: String?
    }

    static func newChallengeID() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return "c_" + String((0..<16).map { _ in chars.randomElement()! })
    }

    func createChallenge(id: String, title: String, metric: String, target: Double, cover: String?, rules: String) async throws {
        var row: [String: Any] = ["id": id, "title": String(title.prefix(60)), "metric": metric,
                                  "target": target, "rules": String(rules.prefix(280))]
        if let cover { row["cover"] = cover }
        _ = try await request("rest/v1/challenges", method: "POST", json: [row],
                              headers: ["Prefer": "resolution=ignore-duplicates,return=minimal"])
    }

    /// Posts your result (and video, if given) to a shared challenge.
    func postEntry(challengeID: String, name: String, result: Double, video: URL?) async throws {
        try await ensureSession()
        guard let uid = userID else { throw Failure.signedOut }
        var path: String? = nil
        if let video {
            let small = try await Self.shrink(video)
            defer { try? FileManager.default.removeItem(at: small) }
            let p = "\(challengeID)/\(uid)/\(UUID().uuidString.lowercased()).mp4"
            try await upload(small, to: p)
            path = p
        }
        var row: [String: Any] = ["challenge_id": challengeID, "name": String(name.prefix(40)), "result": result]
        if let path { row["video_path"] = path }
        _ = try await request("rest/v1/entries", method: "POST", json: [row], headers: ["Prefer": "return=minimal"])
    }

    /// Everyone's results on a challenge you're part of.
    func entries(challengeID: String) async throws -> [Entry] {
        let q = challengeID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? challengeID
        let data = try await request("rest/v1/entries?challenge_id=eq.\(q)&select=id,challenge_id,user_id,name,result,video_path&order=result.desc",
                                     method: "GET", json: nil)
        return try JSONDecoder().decode([Entry].self, from: data)
    }

    /// A link to play a challenge video for the next hour.
    func videoURL(path: String) async throws -> URL {
        let data = try await request("storage/v1/object/sign/videos/\(path)", method: "POST", json: ["expiresIn": 3600])
        struct Signed: Decodable { let signedURL: String }
        let s = try JSONDecoder().decode(Signed.self, from: data)
        guard let base = Self.config?.url, let url = URL(string: base.absoluteString + "/storage/v1" + s.signedURL) else { throw Failure.server(0, "Bad video link") }
        return url
    }

    func report(entryID: String, userID: String, reason: String) async throws {
        _ = try await request("rest/v1/reports", method: "POST",
                              json: [["entry_id": entryID, "reported_user": userID, "reason": String(reason.prefix(200))]],
                              headers: ["Prefer": "return=minimal"])
    }

    func block(userID: String) async throws {
        _ = try await request("rest/v1/blocks", method: "POST", json: [["blocked": userID]],
                              headers: ["Prefer": "resolution=ignore-duplicates,return=minimal"])
    }

    private func myVideoPaths() async throws -> [String] {
        guard let uid = userID else { return [] }
        let data = try await request("rest/v1/entries?user_id=eq.\(uid)&select=video_path", method: "GET", json: nil)
        struct Row: Decodable { let video_path: String? }
        return try JSONDecoder().decode([Row].self, from: data).compactMap(\.video_path)
    }

    // MARK: Plumbing

    private func rpc(_ name: String, _ args: [String: Any]) async throws {
        _ = try await request("rest/v1/rpc/\(name)", method: "POST", json: args)
    }

    private func upload(_ file: URL, to path: String) async throws {
        guard let cfg = Self.config else { throw Failure.off }
        var req = URLRequest(url: cfg.url.appendingPathComponent("storage/v1/object/videos/" + path))
        req.httpMethod = "POST"
        req.setValue(cfg.key, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        req.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        req.setValue("true", forHTTPHeaderField: "x-upsert")
        req.timeoutInterval = 300
        let (data, resp) = try await URLSession.shared.upload(for: req, fromFile: file)
        try Self.check(resp, data)
    }

    /// An authorised request, refreshing the session once if it has expired.
    private func request(_ path: String, method: String, json: Any?, headers: [String: String] = [:]) async throws -> Data {
        guard let cfg = Self.config else { throw Failure.off }
        var req = URLRequest(url: URL(string: cfg.url.absoluteString + "/" + path)!)
        req.httpMethod = method
        req.setValue(cfg.key, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let json { req.httpBody = try JSONSerialization.data(withJSONObject: json) }
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)
        return data
    }

    /// Unauthorised (or token-carrying) call, for sign-in endpoints.
    private func call(_ path: String, body: Any, token: String?) async throws -> Data {
        guard let cfg = Self.config else { throw Failure.off }
        var req = URLRequest(url: URL(string: cfg.url.absoluteString + "/" + path)!)
        req.httpMethod = "POST"
        req.setValue(cfg.key, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token ?? cfg.key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)
        return data
    }

    private func accessToken() async throws -> String {
        guard var a = auth else { throw Failure.signedOut }
        if a.expires.timeIntervalSinceNow > 60 { return a.access }
        do {
            let data = try await call("auth/v1/token?grant_type=refresh_token", body: ["refresh_token": a.refresh], token: nil)
            a = try Self.parseAuth(data)
            auth = a
            return a.access
        } catch Failure.server(let code, _) where (400..<500).contains(code) {
            auth = nil
            throw Failure.signedOut
        }
    }

    nonisolated static func parseAuth(_ data: Data) throws -> Auth {
        struct Token: Decodable {
            struct User: Decodable { let id: String; let is_anonymous: Bool? }
            let access_token: String
            let refresh_token: String
            let expires_in: Double
            let user: User
        }
        let t = try JSONDecoder().decode(Token.self, from: data)
        return Auth(access: t.access_token, refresh: t.refresh_token, expires: Date().addingTimeInterval(t.expires_in),
                    userID: t.user.id, anonymous: t.user.is_anonymous ?? false)
    }

    nonisolated static func check(_ resp: URLResponse, _ data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { throw Failure.server(0, "No response") }
        guard (200..<300).contains(http.statusCode) else {
            struct Msg: Decodable { let message: String?; let msg: String?; let error_description: String? }
            let m = (try? JSONDecoder().decode(Msg.self, from: data)).flatMap { $0.message ?? $0.msg ?? $0.error_description } ?? ""
            throw Failure.server(http.statusCode, m)
        }
    }

    /// A 720p copy for sharing: small enough to upload quickly.
    nonisolated static func shrink(_ url: URL) async throws -> URL {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        guard let s = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPreset1280x720) else {
            try FileManager.default.copyItem(at: url, to: out); return out
        }
        s.outputURL = out
        s.outputFileType = .mp4
        s.shouldOptimizeForNetworkUse = true
        await s.export()
        guard s.status == .completed else { throw s.error ?? Failure.server(0, "Couldn't prepare the video") }
        return out
    }

    // MARK: Sign in with Apple helpers

    /// A random value Apple signs into its token, so the token can't be replayed.
    nonisolated static func makeNonce() -> (raw: String, hashed: String) {
        let raw = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let hashed = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        return (raw, hashed)
    }
}

/// The session lives in the Keychain, not in plain settings.
private enum Keychain {
    static let account = "rep.backend.session"

    static func save(_ auth: Backend.Auth?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let auth, let data = try? JSONEncoder().encode(auth) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> Backend.Auth? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Backend.Auth.self, from: data)
    }
}
