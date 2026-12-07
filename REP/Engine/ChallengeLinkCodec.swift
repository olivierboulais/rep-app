import Foundation

/// The data a challenge link carries. No video and no health data (PRD §14):
/// only what is needed to rebuild the challenge and its design on another phone.
struct ChallengePayload: Codable, Equatable {
    static let currentVersion = 1

    var v: Int = ChallengePayload.currentVersion
    var challenge: Challenge
    var senderName: String?
    /// Nil when the challenge is shared before the sender has done it.
    var senderResult: Double?
    var collection: GraphicsCollection
    var accent: RGBAColor
    /// The sender's layout, so the recipient can "Make it yours".
    var layers: [WidgetLayer]
    var createdAt: Date
    /// True when this is someone's answer to your challenge: senderName and
    /// senderResult are then theirs. Nil for a challenge.
    var reply: Bool? = nil
    /// The photo to show (a library cover name, e.g. "pushups").
    var cover: String? = nil
}

/// Encodes a challenge into a compact URL and validates incoming ones.
/// Incoming links are untrusted: size, version and values are checked.
enum ChallengeLinkCodec {
    /// The challenge page (docs/c in this repo, on GitHub Pages). It shows the
    /// challenge to anyone and opens REP with rep://c?p=….
    static let host = "olivierboulais.github.io"
    static let path = "/rep-app/c/"
    static let maxPayloadBytes = 6_000

    enum DecodeError: Error, Equatable {
        case notAChallengeLink, tooLarge, malformed, unsupportedVersion, invalidValues
    }

    static func url(for payload: ChallengePayload) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(payload)
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = [URLQueryItem(name: "p", value: base64URL(data))]
        return components.url!
    }

    /// Accepts https://<host>/c?p=… and rep://c?p=… (for testing without a domain).
    static func decode(_ url: URL) throws -> ChallengePayload {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw DecodeError.notAChallengeLink }
        let isWeb = components.scheme == "https" && components.host == host
            && ["/c", "/rep-app/c", "/rep-app/c/"].contains(components.path)
        let isScheme = components.scheme == "rep" && (components.host == "c" || components.path == "/c")
        guard isWeb || isScheme, let encoded = components.queryItems?.first(where: { $0.name == "p" })?.value else {
            throw DecodeError.notAChallengeLink
        }
        guard encoded.utf8.count <= maxPayloadBytes * 2 else { throw DecodeError.tooLarge }
        guard let data = fromBase64URL(encoded) else { throw DecodeError.malformed }
        guard data.count <= maxPayloadBytes else { throw DecodeError.tooLarge }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let payload: ChallengePayload
        do { payload = try decoder.decode(ChallengePayload.self, from: data) } catch { throw DecodeError.malformed }
        guard payload.v == ChallengePayload.currentVersion else { throw DecodeError.unsupportedVersion }
        try validate(payload)
        return payload
    }

    static func validate(_ p: ChallengePayload) throws {
        let validResult = (p.senderResult.map { $0.isFinite && $0 >= 0 && $0 < 100_000 } ?? true)
            && p.challenge.suggestedTarget.isFinite && p.challenge.suggestedTarget >= 0 && p.challenge.suggestedTarget < 100_000
        let validText = p.challenge.title.count <= 60 && p.challenge.exercise.count <= 40
            && (p.senderName?.count ?? 0) <= 40 && p.challenge.rules.count <= 8 && p.challenge.rules.allSatisfy { $0.count <= 140 }
        let validLayers = p.layers.count <= 12 && p.layers.allSatisfy { layer in
            (0...1).contains(layer.transform.center.x) && (0...1).contains(layer.transform.center.y)
                && (0.1...5).contains(layer.transform.scale) && layer.data.repMarks.count <= 1000
                && layer.data.text.count <= 120 && layer.data.label.count <= 40
        }
        let validCover = p.cover.map { c in c.count <= 40 && c.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") } } ?? true
        guard validResult, validText, validLayers, validCover else { throw DecodeError.invalidValues }
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func fromBase64URL(_ string: String) -> Data? {
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        return Data(base64Encoded: s)
    }
}
