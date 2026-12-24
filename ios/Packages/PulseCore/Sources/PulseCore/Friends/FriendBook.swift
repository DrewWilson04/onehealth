import Foundation

/// Someone as they appear in friends lists.
public struct FriendPerson: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var username: String?

    public init(id: String, name: String, username: String? = nil) {
        self.id = id
        self.name = name
        self.username = username
    }
}

/// "`from` wants to be friends with `to`." Two people are friends when each
/// has a link to the other, so nobody becomes a friend without agreeing.
public struct FriendLink: Sendable, Hashable {
    public var from: FriendPerson
    public var to: FriendPerson

    public init(from: FriendPerson, to: FriendPerson) {
        self.from = from
        self.to = to
    }
}

/// Friends, requests waiting for me, and requests I sent.
public struct FriendBook: Sendable, Equatable {
    public var friends: [FriendPerson] = []
    public var requests: [FriendPerson] = []
    public var sent: [FriendPerson] = []

    public init() {}

    /// - Parameters:
    ///   - mine: links I made.
    ///   - theirs: links other people made to me.
    ///   - hidden: people whose request I declined, or whom I removed.
    ///   - blocked: people who shouldn't appear anywhere.
    public init(mine: [FriendLink], theirs: [FriendLink], hidden: Set<String> = [], blocked: Set<String> = []) {
        let incoming = Dictionary(theirs.map { ($0.from.id, $0.from) }, uniquingKeysWith: { a, _ in a }).filter { !blocked.contains($0.key) }
        let outgoing = Dictionary(mine.map { ($0.to.id, $0.to) }, uniquingKeysWith: { a, _ in a }).filter { !blocked.contains($0.key) }
        // Their own link carries the name they use now.
        friends = Self.sorted(incoming.values.filter { outgoing[$0.id] != nil })
        requests = Self.sorted(incoming.values.filter { outgoing[$0.id] == nil && !hidden.contains($0.id) })
        sent = Self.sorted(outgoing.values.filter { incoming[$0.id] == nil })
    }

    private static func sorted(_ p: [FriendPerson]) -> [FriendPerson] {
        p.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }
}

public enum Username {
    public static let maxLength = 20
    static let reserved: Set<String> = ["admin", "administrator", "apple", "help", "moderator", "official", "pulseboard", "root", "staff", "support", "system"]

    /// Lowercase, without spaces around it or a leading @.
    public static func clean(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.hasPrefix("@") ? String(t.dropFirst()) : t
    }

    /// What's wrong with a cleaned username, or nil if it can be used.
    public static func problem(_ s: String) -> String? {
        if s.count < 3 { return "Use at least 3 characters." }
        if s.count > maxLength { return "Use \(maxLength) characters or fewer." }
        let letters = Set("abcdefghijklmnopqrstuvwxyz"), digits = Set("0123456789")
        guard s.allSatisfy({ letters.contains($0) || digits.contains($0) || $0 == "_" }) else {
            return "Use only letters, numbers and underscores."
        }
        // All digits would look like a friend code.
        guard s.contains(where: letters.contains) else { return "Include at least one letter." }
        return reserved.contains(s) ? "That username isn't available." : nil
    }
}

/// A short-lived 5-digit code. There are only 100,000, so each one lasts a few
/// minutes, and using it only sends a request.
public enum FriendCode {
    public static let lifetime: TimeInterval = 10 * 60

    public static func random() -> String {
        let n = String(Int.random(in: 0..<100_000))
        return String(repeating: "0", count: 5 - n.count) + n
    }

    /// The code in what someone typed ("48 213" works), or nil if it isn't one.
    public static func parse(_ s: String) -> String? {
        let t = s.filter { !$0.isWhitespace && $0 != "-" }
        return t.count == 5 && t.allSatisfy { ("0"..."9").contains($0) } ? t : nil
    }
}
