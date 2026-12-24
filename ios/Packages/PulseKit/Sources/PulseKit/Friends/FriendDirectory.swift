import Foundation
import Observation
import CloudKit
import PulseCore

/// Finding and adding friends, with no server of our own.
///
/// The app's *public* iCloud database holds what others need to find you: a
/// name, an optional username, a short-lived code, and who asked to be friends
/// with whom. No health data goes there. Your *private* iCloud database holds
/// who you declined or blocked, and the key that opens invitations sent to you.
///
/// Nothing is created until the user turns friends on. A person's ID is their
/// iCloud user ID for this app, the same one competitions already use. Apple
/// stamps every public record with its creator, and records whose creator
/// doesn't match the person they claim to be from are ignored.
@MainActor
@Observable
public final class FriendDirectory {
    public struct Invite: Identifiable, Hashable, Sendable {
        public var id: String
        public var from: FriendPerson
        public var invitation: CompetitionInvitation
    }

    public struct Code: Equatable, Sendable {
        public var text: String
        public var expires: Date
    }

    public enum DirectoryError: LocalizedError {
        case notAvailable, noName, notFound, codeExpired, yourself, usernameTaken, badUsername(String), notOnFriends, badInvite, noCode
        public var errorDescription: String? {
            switch self {
            case .notAvailable: return "Friends need iCloud. Check that you're signed in and online."
            case .noName: return "Add your name first."
            case .notFound: return "No one found. Check the spelling and try again."
            case .codeExpired: return "That code has expired. Ask your friend for a new one."
            case .yourself: return "That's you."
            case .usernameTaken: return "That username is taken."
            case .badUsername(let why): return why
            case .notOnFriends: return "They haven't turned on friends yet. Ask them to open Challenges and tap Add friends."
            case .badInvite: return "That invitation can't be opened. Ask for a new one."
            case .noCode: return "Couldn't make a code. Try again."
            }
        }
    }

    /// Nil until the first check finishes.
    public private(set) var isOn: Bool?
    public private(set) var username: String?
    public private(set) var shareURL: URL?
    public private(set) var code: Code?
    public private(set) var book = FriendBook()
    public private(set) var blocked: [FriendPerson] = []
    public private(set) var invites: [Invite] = []
    /// "challenge|friend" for invitations I sent.
    public private(set) var invited: Set<String> = []
    public private(set) var lastError: String?
    /// Set when the user opens someone's friend link; the app shows who it is.
    public var openedLink: FriendPerson.ID?

    public var waiting: Int { book.requests.count + invites.count }

    @ObservationIgnored private let container: CKContainer?
    @ObservationIgnored private let friends: FriendsService
    @ObservationIgnored private var mine: [FriendLink] = []
    @ObservationIgnored private var theirs: [FriendLink] = []
    @ObservationIgnored private var saved = Saved()
    @ObservationIgnored private var privateKey: Data?
    /// Searches in the public database can lag a little behind changes, so
    /// what this device just did wins for a couple of minutes.
    @ObservationIgnored private var justAdded: [String: (link: FriendLink, at: Date)] = [:]
    @ObservationIgnored private var justRemoved: [String: Date] = [:]

    /// Remembered so a launch only talks to iCloud for people who use friends.
    public static var wasOn: Bool { UserDefaults.standard.bool(forKey: onKey) }
    private static let onKey = "friends.directoryOn"
    private static let codeKey = "friends.code"

    private static let zone = CKRecordZone.ID(zoneName: "friends", ownerName: CKCurrentUserDefaultName)
    private static let settingsID = CKRecord.ID(recordName: "settings", zoneID: zone)
    static let linkPrefix = "friend-"

    private enum RecordType {
        static let profile = "FriendProfile", username = "FriendUsername", code = "FriendCode"
        static let link = "FriendLink", invite = "CompetitionInvite"
        static let settings = "FriendSettings", card = "FriendCard"
    }

    /// Private choices, synced between the user's devices.
    private struct Saved: Codable, Equatable {
        var hidden: Set<String> = []
        var blocked: [FriendPerson] = []
        var dismissedInvites: Set<String> = []
    }

    public init(containerID: String, friends: FriendsService) {
        container = containerID.isEmpty ? nil : CKContainer(identifier: containerID)
        self.friends = friends
    }

    private func ready() throws -> (CKContainer, String) {
        guard let container, friends.status == .available, let me = friends.myID else { throw DirectoryError.notAvailable }
        return (container, me)
    }

    private var myPerson: FriendPerson {
        FriendPerson(id: friends.myID ?? "", name: friends.displayName, username: username)
    }

    // MARK: Loading

    /// Call after `FriendsService.refresh()`, which checks the iCloud account.
    public func refresh() async {
        guard let (c, me) = try? ready() else { return }
        do {
            guard let settings = try await fetch(Self.settingsID, in: c.privateCloudDatabase),
                  let profile = try await fetch(Self.profileID(me), in: c.publicCloudDatabase) else {
                setOn(false)
                return
            }
            read(settings)
            username = profile["username"] as? String
            setOn(true)

            async let outgoing = query(RecordType.link, field: "from", me, c)
            async let incoming = query(RecordType.link, field: "to", me, c)
            async let received = query(RecordType.invite, field: "to", me, c)
            async let sent = query(RecordType.invite, field: "from", me, c)
            let (o, i, r, s) = try await (outgoing, incoming, received, sent)

            mine = o.filter { creator($0) == me }.compactMap(Self.decodeLink)
            theirs = i.filter { creator($0) == $0["from"] as? String }.compactMap(Self.decodeLink)
            rebuild()
            readInvites(r)
            await tidySentInvites(s.filter { creator($0) == me }, c)
            await dropExpiredCode(c)
            if shareURL == nil { shareURL = try? await loadShareURL(c, me) }
            if friends.hasName, profile["name"] as? String != friends.displayName { try await publishName(profile, c) }
            lastError = nil
        } catch {
            lastError = Self.message(error)
        }
    }

    private func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.onKey)
    }

    private func rebuild() {
        let now = Date()
        justAdded = justAdded.filter { now.timeIntervalSince($0.value.at) < 120 }
        justRemoved = justRemoved.filter { now.timeIntervalSince($0.value) < 120 }
        mine.removeAll { justAdded[$0.to.id] != nil || justRemoved[$0.to.id] != nil }
        mine += justAdded.values.map(\.link)
        book = FriendBook(mine: mine, theirs: theirs, hidden: saved.hidden, blocked: Set(saved.blocked.map(\.id)))
        blocked = saved.blocked
        let ids = Set(book.friends.map(\.id))
        invites.removeAll { !ids.contains($0.from.id) }
    }

    private func readInvites(_ records: [CKRecord]) {
        guard let key = privateKey else { return }
        let today = DayKey.today()
        let known = Dictionary(book.friends.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let joined = Set(friends.competitions.map(\.challenge.id))
        invites = records.compactMap { r in
            guard let from = creator(r), let friend = known[from], !saved.dismissedInvites.contains(r.recordID.recordName),
                  let data = r["sealed"] as? Data, let i = try? InvitationSeal.open(data, with: key), i.isSafe,
                  !joined.contains(i.challengeID), let end = DayKey(string: i.end), end >= today else { return nil }
            return Invite(id: r.recordID.recordName, from: friend, invitation: i)
        }.sorted { $0.id < $1.id }
    }

    // MARK: Turning on, username, code

    /// Creates the user's entry so friends can find them. The username is optional.
    public func turnOn(username wanted: String?) async throws {
        let (c, me) = try ready()
        guard friends.hasName else { throw DirectoryError.noName }
        do {
            _ = try await c.privateCloudDatabase.save(CKRecordZone(zoneID: Self.zone))
            let settings = try await changeSettings(c) { _ in }
            guard let key = settings.encryptedValues["key"] as? Data else { throw DirectoryError.notAvailable }
            privateKey = key
            let p = try await fetch(Self.profileID(me), in: c.publicCloudDatabase) ?? CKRecord(recordType: RecordType.profile, recordID: Self.profileID(me))
            username = p["username"] as? String
            p["name"] = friends.displayName as CKRecordValue
            p["key"] = try InvitationSeal.publicKey(for: key) as CKRecordValue
            _ = try await c.publicCloudDatabase.modifyRecords(saving: [p], deleting: [], savePolicy: .allKeys).saveResults[p.recordID]?.get()
        } catch let e as DirectoryError { throw e } catch { throw Self.friendly(error) }
        setOn(true)
        shareURL = try? await loadShareURL(c, me)
        if let wanted, !wanted.isEmpty { try await setUsername(wanted) }
        await refresh()
    }

    /// Usernames are unique because each one is the name of a public record,
    /// and iCloud lets only one person create it.
    public func setUsername(_ raw: String) async throws {
        let (c, me) = try ready()
        let new = Username.clean(raw)
        if let p = Username.problem(new) { throw DirectoryError.badUsername(p) }
        guard new != username else { return }
        let db = c.publicCloudDatabase
        do {
            let rec = CKRecord(recordType: RecordType.username, recordID: Self.usernameID(new))
            rec["owner"] = me as CKRecordValue
            do { _ = try await db.save(rec) } catch let e as CKError where e.code == .serverRecordChanged {
                guard let there = try await fetch(rec.recordID, in: db), creator(there) == me else { throw DirectoryError.usernameTaken }
            }
            guard let profile = try await fetch(Self.profileID(me), in: db) else { throw DirectoryError.notAvailable }
            let old = username
            username = new
            do { try await publishName(profile, c) } catch { username = old; throw error }
            if let old { _ = try? await db.deleteRecord(withID: Self.usernameID(old)) }
        } catch let e as DirectoryError { throw e } catch { throw Self.friendly(error) }
    }

    /// Puts the current name and username on my profile and on links I made.
    private func publishName(_ profile: CKRecord, _ c: CKContainer) async throws {
        profile["name"] = friends.displayName as CKRecordValue
        profile["username"] = username as CKRecordValue?
        let me = myPerson
        let links = mine.map { Self.encode(FriendLink(from: me, to: $0.to)) }
        let all = [profile] + links
        for start in stride(from: 0, to: all.count, by: 200) {
            let part = Array(all[start..<min(start + 200, all.count)])
            let r = try await c.publicCloudDatabase.modifyRecords(saving: part, deleting: [], savePolicy: .allKeys, atomically: false)
            for (_, result) in r.saveResults { _ = try result.get() }
        }
    }

    /// A new 5-digit code that finds me for the next 10 minutes.
    public func makeCode() async throws {
        let (c, me) = try ready()
        await deleteCode(c)
        for _ in 0..<12 {
            let text = FriendCode.random(), expires = Date().addingTimeInterval(FriendCode.lifetime)
            let rec = CKRecord(recordType: RecordType.code, recordID: Self.codeID(text))
            rec["owner"] = me as CKRecordValue
            rec["expiresAt"] = expires as CKRecordValue
            do {
                _ = try await c.publicCloudDatabase.save(rec)
                UserDefaults.standard.set(text, forKey: Self.codeKey)
                code = Code(text: text, expires: expires)
                return
            } catch let e as CKError where e.code == .serverRecordChanged {
                continue   // someone else has this code
            } catch { throw Self.friendly(error) }
        }
        throw DirectoryError.noCode
    }

    private func dropExpiredCode(_ c: CKContainer) async {
        // A code left over from an earlier launch is no longer on screen.
        if code.map({ $0.expires <= Date() }) ?? true { await deleteCode(c) }
    }

    private func deleteCode(_ c: CKContainer) async {
        code = nil
        guard let old = UserDefaults.standard.string(forKey: Self.codeKey) else { return }
        do { _ = try await c.publicCloudDatabase.deleteRecord(withID: Self.codeID(old)) } catch let e as CKError where e.code == .unknownItem {} catch { return }
        UserDefaults.standard.removeObject(forKey: Self.codeKey)
    }

    // MARK: Finding people

    /// Finds the one person with exactly this username or code.
    public func find(_ typed: String) async throws -> FriendPerson {
        let (c, _) = try ready()
        do {
            if let digits = FriendCode.parse(typed) {
                guard let rec = try await fetch(Self.codeID(digits), in: c.publicCloudDatabase), let id = creator(rec) else { throw DirectoryError.notFound }
                guard let end = rec["expiresAt"] as? Date, end > Date() else { throw DirectoryError.codeExpired }
                return try await person(id)
            }
            let name = Username.clean(typed)
            guard Username.problem(name) == nil,
                  let rec = try await fetch(Self.usernameID(name), in: c.publicCloudDatabase), let id = creator(rec) else { throw DirectoryError.notFound }
            return try await person(id)
        } catch let e as DirectoryError { throw e } catch { throw Self.friendly(error) }
    }

    /// Looks someone up by ID, from a friend link or a shared competition.
    public func person(_ id: String) async throws -> FriendPerson {
        let (c, me) = try ready()
        if id == me { throw DirectoryError.yourself }
        do {
            let p = try await profile(id, c)
            return FriendPerson(id: id, name: Self.tidyName(p["name"]), username: p["username"] as? String)
        } catch let e as DirectoryError { throw e } catch { throw Self.friendly(error) }
    }

    private func profile(_ id: String, _ c: CKContainer) async throws -> CKRecord {
        guard let p = try await fetch(Self.profileID(id), in: c.publicCloudDatabase), creator(p) == id else { throw DirectoryError.notOnFriends }
        return p
    }

    // MARK: Adding and removing

    /// Sends a request, or accepts theirs if they already asked.
    public func add(_ p: FriendPerson) async throws {
        let (c, me) = try ready()
        guard p.id != me else { throw DirectoryError.yourself }
        guard isOn == true else { throw DirectoryError.notAvailable }
        let link = FriendLink(from: myPerson, to: p)
        do {
            let rec = Self.encode(link)
            _ = try await c.publicCloudDatabase.modifyRecords(saving: [rec], deleting: [], savePolicy: .allKeys).saveResults[rec.recordID]?.get()
            if saved.hidden.contains(p.id) || saved.blocked.contains(where: { $0.id == p.id }) {
                try await changeSettings(c) { $0.hidden.remove(p.id); $0.blocked.removeAll { $0.id == p.id } }
            }
        } catch { throw Self.friendly(error) }
        justRemoved[p.id] = nil
        justAdded[p.id] = (link, Date())
        rebuild()
    }

    public func decline(_ p: FriendPerson) async throws {
        let (c, _) = try ready()
        do { try await changeSettings(c) { $0.hidden.insert(p.id) } } catch { throw Self.friendly(error) }
        rebuild()
    }

    /// Removes a friend, or takes back a request I sent. They aren't told.
    public func remove(_ p: FriendPerson, block: Bool = false) async throws {
        let (c, me) = try ready()
        do {
            // First, so their link can't show up again as a new request.
            try await changeSettings(c) {
                if block { $0.blocked.removeAll { $0.id == p.id }; $0.blocked.append(p) } else { $0.hidden.insert(p.id) }
            }
            try await delete([Self.linkID(from: me, to: p.id)], in: c.publicCloudDatabase)
        } catch { throw Self.friendly(error) }
        justAdded[p.id] = nil
        justRemoved[p.id] = Date()
        rebuild()
    }

    public func unblock(_ p: FriendPerson) async throws {
        let (c, _) = try ready()
        do { try await changeSettings(c) { $0.blocked.removeAll { $0.id == p.id }; $0.hidden.insert(p.id) } } catch { throw Self.friendly(error) }
        rebuild()
    }

    // MARK: Competition invitations

    public func hasInvited(_ p: FriendPerson, to comp: FriendCompetition) -> Bool { invited.contains("\(comp.challenge.id)|\(p.id)") }

    public func invite(_ p: FriendPerson, to comp: FriendCompetition) async throws {
        let (c, me) = try ready()
        guard let url = comp.shareURL else { throw FriendsService.FriendsError.noShareLink }
        do {
            guard let key = try await profile(p.id, c)["key"] as? Data else { throw DirectoryError.notOnFriends }
            let i = CompetitionInvitation(challengeID: comp.challenge.id, title: comp.challenge.title,
                                          rule: FriendLeaderboard.ruleDescription(comp.challenge), end: comp.challenge.end, url: url)
            let rec = CKRecord(recordType: RecordType.invite, recordID: CKRecord.ID(recordName: "invite-\(comp.challenge.id)-\(me)-\(p.id)"))
            rec["from"] = me as CKRecordValue
            rec["to"] = p.id as CKRecordValue
            rec["challenge"] = comp.challenge.id as CKRecordValue
            rec["sealed"] = try InvitationSeal.seal(i, to: key) as CKRecordValue
            _ = try await c.publicCloudDatabase.modifyRecords(saving: [rec], deleting: [], savePolicy: .allKeys).saveResults[rec.recordID]?.get()
            invited.insert("\(comp.challenge.id)|\(p.id)")
        } catch let e as DirectoryError { throw e } catch { throw Self.friendly(error) }
    }

    public func join(_ i: Invite) async throws {
        let (c, _) = try ready()
        guard i.invitation.isSafe else { throw DirectoryError.badInvite }
        let metadata: CKShare.Metadata
        do { metadata = try await c.shareMetadata(for: i.invitation.url) } catch let e as CKError where e.code == .unknownItem {
            throw DirectoryError.badInvite
        } catch { throw Self.friendly(error) }
        await friends.accept(metadata)
        guard friends.competitions.contains(where: { $0.challenge.id == i.invitation.challengeID }) else { throw DirectoryError.badInvite }
        invites.removeAll { $0.id == i.id }
    }

    public func dismiss(_ i: Invite) async throws {
        let (c, _) = try ready()
        do { try await changeSettings(c) { $0.dismissedInvites.insert(i.id) } } catch { throw Self.friendly(error) }
        invites.removeAll { $0.id == i.id }
    }

    /// Deletes invitations I sent once they're two months old.
    private func tidySentInvites(_ records: [CKRecord], _ c: CKContainer) async {
        let old = records.filter { ($0.creationDate ?? Date()) < Date().addingTimeInterval(-60 * 86_400) }
        invited.formUnion(records.compactMap { r in
            guard let ch = r["challenge"] as? String, let to = r["to"] as? String else { return nil }
            return "\(ch)|\(to)"
        })
        if !old.isEmpty { try? await delete(old.map(\.recordID), in: c.publicCloudDatabase) }
    }

    // MARK: Friend link

    /// True if this is a friend link rather than a competition. The link is an
    /// iCloud share of a tiny record whose name holds the person's ID. It's
    /// never joined, so any number of people can use the same link.
    public func open(_ metadata: CKShare.Metadata) -> Bool {
        guard let name = metadata.hierarchicalRootRecordID?.recordName, name.hasPrefix(Self.linkPrefix) else { return false }
        openedLink = String(name.dropFirst(Self.linkPrefix.count))
        return true
    }

    private func loadShareURL(_ c: CKContainer, _ me: String) async throws -> URL? {
        let db = c.privateCloudDatabase
        let id = CKRecord.ID(recordName: Self.linkPrefix + me, zoneID: Self.zone)
        let card = try await fetch(id, in: db) ?? CKRecord(recordType: RecordType.card, recordID: id)
        if let ref = card.share { return (try await fetch(ref.recordID, in: db) as? CKShare)?.url }
        let share = CKShare(rootRecord: card)
        share[CKShare.SystemFieldKey.title] = "Add me as a friend" as CKRecordValue
        share.publicPermission = .readOnly
        let r = try await db.modifyRecords(saving: [card, share], deleting: [])
        return (try r.saveResults[share.recordID]?.get() as? CKShare)?.url
    }

    // MARK: Deleting

    /// Removes everything friends created, in both databases.
    public func deleteAll() async throws {
        guard let (c, me) = try? ready() else {
            // No iCloud account means nothing here can be reached.
            if Self.wasOn { throw DirectoryError.notAvailable }
            return
        }
        let db = c.publicCloudDatabase
        await deleteCode(c)
        let profile = try await fetch(Self.profileID(me), in: db)
        var ids = Set(justAdded.keys.map { Self.linkID(from: me, to: $0) })
        for type in [RecordType.link, RecordType.invite] {
            ids.formUnion(try await query(type, field: "from", me, c).filter { creator($0) == me }.map(\.recordID))
        }
        if let u = username ?? profile?["username"] as? String { ids.insert(Self.usernameID(u)) }
        try await delete(Array(ids), in: db)
        // Last, so trying again after a problem still finds the username.
        if profile != nil { try await delete([Self.profileID(me)], in: db) }
        do { _ = try await c.privateCloudDatabase.deleteRecordZone(withID: Self.zone) } catch let e as CKError where Self.isMissing(e) {}
        reset()
    }

    private func reset() {
        setOn(false)
        username = nil; shareURL = nil; code = nil; lastError = nil; privateKey = nil; openedLink = nil
        mine = []; theirs = []; justAdded = [:]; justRemoved = [:]
        saved = Saved(); blocked = []; invites = []; invited = []; book = FriendBook()
    }

    // MARK: Private settings

    private func read(_ r: CKRecord) {
        saved = (r.encryptedValues["choices"] as? Data).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        privateKey = r.encryptedValues["key"] as? Data
    }

    /// Applies a change to the newest copy, so two devices don't undo each other.
    @discardableResult
    private func changeSettings(_ c: CKContainer, _ change: (inout Saved) -> Void) async throws -> CKRecord {
        let db = c.privateCloudDatabase
        for attempt in 0... {
            let rec = try await fetch(Self.settingsID, in: db) ?? CKRecord(recordType: RecordType.settings, recordID: Self.settingsID)
            var s = (rec.encryptedValues["choices"] as? Data).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
            change(&s)
            rec.encryptedValues["choices"] = try JSONEncoder().encode(s)
            if rec.encryptedValues["key"] as? Data == nil { rec.encryptedValues["key"] = InvitationSeal.newPrivateKey() }
            do {
                let done = try await db.save(rec)
                saved = s
                return done
            } catch let e as CKError where e.code == .serverRecordChanged && attempt < 3 { continue }
        }
        throw DirectoryError.notAvailable
    }

    // MARK: Records

    private static func profileID(_ id: String) -> CKRecord.ID { CKRecord.ID(recordName: "profile-\(id)") }
    private static func usernameID(_ u: String) -> CKRecord.ID { CKRecord.ID(recordName: "username-\(u)") }
    private static func codeID(_ c: String) -> CKRecord.ID { CKRecord.ID(recordName: "code-\(c)") }
    private static func linkID(from: String, to: String) -> CKRecord.ID { CKRecord.ID(recordName: "link-\(from)-\(to)") }

    private static func encode(_ l: FriendLink) -> CKRecord {
        let r = CKRecord(recordType: RecordType.link, recordID: linkID(from: l.from.id, to: l.to.id))
        r["from"] = l.from.id as CKRecordValue
        r["to"] = l.to.id as CKRecordValue
        r["name"] = l.from.name as CKRecordValue
        r["username"] = l.from.username as CKRecordValue?
        r["toName"] = l.to.name as CKRecordValue
        r["toUsername"] = l.to.username as CKRecordValue?
        return r
    }

    private static func decodeLink(_ r: CKRecord) -> FriendLink? {
        guard let from = r["from"] as? String, let to = r["to"] as? String else { return nil }
        return FriendLink(from: FriendPerson(id: from, name: tidyName(r["name"]), username: r["username"] as? String),
                          to: FriendPerson(id: to, name: tidyName(r["toName"]), username: r["toUsername"] as? String))
    }

    /// Other people's names are shown on one short line, whatever they sent.
    private static func tidyName(_ v: Any?) -> String {
        let s = (v as? String ?? "").components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? "Friend" : String(s.prefix(30))
    }

    /// Who really created a record. iCloud shows my own as a placeholder.
    private func creator(_ r: CKRecord) -> String? {
        let id = r.creatorUserRecordID?.recordName
        return id == CKCurrentUserDefaultName ? friends.myID : id
    }

    private static func isMissing(_ e: CKError) -> Bool { [.unknownItem, .zoneNotFound, .userDeletedZone].contains(e.code) }

    private func fetch(_ id: CKRecord.ID, in db: CKDatabase) async throws -> CKRecord? {
        do { return try await db.record(for: id) } catch let e as CKError where Self.isMissing(e) { return nil }
    }

    private func delete(_ ids: [CKRecord.ID], in db: CKDatabase) async throws {
        for start in stride(from: 0, to: ids.count, by: 200) {
            let r = try await db.modifyRecords(saving: [], deleting: Array(ids[start..<min(start + 200, ids.count)]), atomically: false)
            for (_, result) in r.deleteResults {
                do { try result.get() } catch let e as CKError where Self.isMissing(e) {}
            }
        }
    }

    private func query(_ type: String, field: String, _ value: String, _ c: CKContainer) async throws -> [CKRecord] {
        let db = c.publicCloudDatabase
        do {
            var page = try await db.records(matching: CKQuery(recordType: type, predicate: NSPredicate(format: "%K == %@", field, value)))
            var out = page.matchResults.compactMap { try? $0.1.get() }
            while let next = page.queryCursor, out.count < 1000 {
                page = try await db.records(continuingMatchFrom: next)
                out += page.matchResults.compactMap { try? $0.1.get() }
            }
            return out
        } catch let e as CKError where e.code == .unknownItem {
            return []   // nobody has made one yet, so iCloud doesn't know the type
        }
    }

    private static func friendly(_ e: Error) -> Error {
        if e is DirectoryError { return e }
        return NSError(domain: "Friends", code: 2, userInfo: [NSLocalizedDescriptionKey: message(e)])
    }

    private static func message(_ e: Error) -> String {
        guard let ck = e as? CKError else { return e.localizedDescription }
        switch ck.code {
        case .networkUnavailable, .networkFailure: return "You're offline. Try again when you're connected."
        case .requestRateLimited, .serviceUnavailable, .zoneBusy: return "iCloud is busy. Try again in a minute."
        case .quotaExceeded: return "Your iCloud storage is full."
        default: return ck.localizedDescription
        }
    }

    #if DEBUG
    /// Tries each iCloud feature friends rely on with throwaway records, then
    /// deletes them. Run it on a device with `-friendsCheck YES`.
    public func check() async -> [String] {
        await friends.refresh()
        guard let (c, me) = try? ready() else { return ["FAIL iCloud isn't available: \(friends.status)"] }
        var out: [String] = []
        let db = c.publicCloudDatabase, tag = "check-" + UUID().uuidString.lowercased()
        var ids: [CKRecord.ID] = []
        func step(_ name: String, _ body: () async throws -> Bool) async {
            do { out.append((try await body() ? "ok   " : "FAIL ") + name) } catch { out.append("FAIL \(name): \(error)") }
        }
        func record(_ type: String, _ fields: [String: CKRecordValue]) -> CKRecord {
            let r = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: "\(type)-\(tag)"))
            for (k, v) in fields { r[k] = v }
            ids.append(r.recordID)
            return r
        }
        let from = tag as CKRecordValue, to = (tag + "-to") as CKRecordValue
        let samples = [
            record(RecordType.link, ["from": from, "to": to, "name": "Test" as CKRecordValue, "username": "test" as CKRecordValue,
                                     "toName": "Test" as CKRecordValue, "toUsername": "test" as CKRecordValue]),
            record(RecordType.invite, ["from": from, "to": to, "challenge": from, "sealed": Data([1]) as CKRecordValue]),
            record(RecordType.profile, ["name": "Test" as CKRecordValue, "username": "test" as CKRecordValue, "key": Data([1]) as CKRecordValue]),
            record(RecordType.code, ["owner": from, "expiresAt": Date() as CKRecordValue]),
            record(RecordType.username, ["owner": from]),
        ]
        for r in samples { await step("save \(r.recordType)") { _ = try await db.save(r); return true } }
        await step("a taken username is refused") {
            do { _ = try await db.save(CKRecord(recordType: RecordType.username, recordID: samples[4].recordID)); return false } catch let e as CKError {
                return e.code == .serverRecordChanged
            }
        }
        await step("iCloud says who made a record") {
            guard let r = try await fetch(samples[0].recordID, in: db) else { return false }
            return creator(r) == me
        }
        for type in [RecordType.link, RecordType.invite] {
            for (field, value) in [("from", tag), ("to", tag + "-to")] {
                await step("search \(type) by \(field)") {
                    for _ in 0..<8 {
                        if try await query(type, field: field, value, c).count == 1 { return true }
                        try await Task.sleep(for: .seconds(2))
                    }
                    return false
                }
            }
        }
        let z = CKRecordZone(zoneName: tag)
        await step("private settings save") {
            _ = try await c.privateCloudDatabase.save(z)
            let r = CKRecord(recordType: RecordType.settings, recordID: CKRecord.ID(recordName: "settings", zoneID: z.zoneID))
            r.encryptedValues["choices"] = Data([1])
            r.encryptedValues["key"] = Data([2])
            _ = try await c.privateCloudDatabase.save(r)
            return try await fetch(r.recordID, in: c.privateCloudDatabase)?.encryptedValues["key"] as? Data == Data([2])
        }
        await step("friend link carries the ID") {
            let card = CKRecord(recordType: RecordType.card, recordID: CKRecord.ID(recordName: Self.linkPrefix + tag, zoneID: z.zoneID))
            let share = CKShare(rootRecord: card)
            share.publicPermission = .readOnly
            let r = try await c.privateCloudDatabase.modifyRecords(saving: [card, share], deleting: [])
            guard let url = (try r.saveResults[share.recordID]?.get() as? CKShare)?.url else { return false }
            return try await c.shareMetadata(for: url).hierarchicalRootRecordID?.recordName == Self.linkPrefix + tag
        }
        await step("clean up") {
            try await delete(ids, in: db)
            _ = try await c.privateCloudDatabase.deleteRecordZone(withID: z.zoneID)
            return try await fetch(ids[0], in: db) == nil
        }
        return out
    }

    /// Example people for screenshots. Nothing is sent to iCloud.
    public func loadExample() {
        isOn = true
        username = "alex_moves"
        shareURL = URL(string: "https://www.icloud.com/share/example")
        code = Code(text: "48213", expires: Date().addingTimeInterval(FriendCode.lifetime))
        book.friends = [FriendPerson(id: "a", name: "Jordan", username: "jordan_lifts"), FriendPerson(id: "b", name: "Priya", username: "priya")]
        book.requests = [FriendPerson(id: "c", name: "Marcus", username: "marcus_runs")]
        book.sent = [FriendPerson(id: "d", name: "Elena")]
    }
    #endif
}
