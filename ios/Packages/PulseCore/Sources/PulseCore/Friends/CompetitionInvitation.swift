import Foundation

/// An invitation to a competition, sent to one friend.
public struct CompetitionInvitation: Codable, Sendable, Hashable {
    public var challengeID: String
    public var title: String
    public var rule: String
    public var end: String
    public var url: URL

    public init(challengeID: String, title: String, rule: String, end: DayKey, url: URL) {
        self.challengeID = challengeID
        self.title = title
        self.rule = rule
        self.end = end.description
        self.url = url
    }

    /// Only iCloud share links are opened, whatever an invitation says.
    public var isSafe: Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "icloud.com" || host.hasSuffix(".icloud.com")
    }
}

#if canImport(CryptoKit)
import CryptoKit

/// Invitations wait in a shared area, and anyone holding the link inside could
/// join. They're sealed so only the friend's own devices can read them.
public enum InvitationSeal {
    struct Envelope: Codable { let key: Data; let box: Data }
    private static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    private static let info = Data("competition-invitation-1".utf8)

    public static func newPrivateKey() -> Data { Curve25519.KeyAgreement.PrivateKey().rawRepresentation }

    public static func publicKey(for privateKey: Data) throws -> Data {
        try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey).publicKey.rawRepresentation
    }

    public static func seal(_ i: CompetitionInvitation, to publicKey: Data) throws -> Data {
        let key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey)
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: info)
        let box = try sender.seal(JSONEncoder().encode(i))
        return try JSONEncoder().encode(Envelope(key: sender.encapsulatedKey, box: box))
    }

    public static func open(_ data: Data, with privateKey: Data) throws -> CompetitionInvitation {
        let e = try JSONDecoder().decode(Envelope.self, from: data)
        let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
        var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: info, encapsulatedKey: e.key)
        return try JSONDecoder().decode(CompetitionInvitation.self, from: recipient.open(e.box))
    }
}
#endif
