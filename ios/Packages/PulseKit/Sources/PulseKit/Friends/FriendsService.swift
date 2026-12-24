import Foundation
import Observation
import CloudKit
import PulseCore

/// What friends see next to a name: the consistency streak. Shared only while
/// the user has streak sharing turned on.
public struct FriendProfile: Hashable, Sendable {
    public var participantID: String
    public var streak: Int
}

/// A friends competition stored in a CloudKit record zone owned by its creator
/// and shared zone-wide (anyone with the invite link can join).
public struct FriendCompetition: Identifiable, Hashable {
    public var id: String { "\(ownerName)|\(zoneName)" }
    public var challenge: Challenge
    public var zoneName: String
    public var ownerName: String
    public var isOwner: Bool
    public var shareURL: URL?
    public var scores: [FriendScore]
    public var profiles: [FriendProfile] = []

    public func streak(of participantID: String) -> Int? {
        profiles.first { $0.participantID == participantID }.map(\.streak)
    }

    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }

    public func isActive(on day: DayKey) -> Bool { challenge.isActive(on: day) }
}

/// Real friend competitions via CloudKit sharing — no server of our own.
///
/// What is shared: the competition settings, each participant's chosen display
/// name, and ONE number per day (their value for the competition's metric),
/// computed on-device from measured data (manual entries and estimated values
/// are excluded). If the user turns on streak sharing, their consistency streak
/// (a number of days) too. Raw health samples, sources and devices never leave
/// the phone.
///
/// NOTE (App Review 5.1.3(ii)): these daily totals are derived from health
/// data and stored in iCloud. This was chosen deliberately for TestFlight with
/// friends; App Review may reject it. The UI only talks to this service, so it
/// can be replaced by a server-backed implementation without UI changes.
@MainActor
@Observable
public final class FriendsService {
    public enum Status: Equatable {
        case checking, available, noAccount, restricted, unavailable(String)
    }

    public private(set) var status: Status = .checking
    public private(set) var competitions: [FriendCompetition] = []
    public private(set) var isLoading = false
    public private(set) var lastError: String?
    public private(set) var myID: String?
    /// Title of a competition the user just joined via an invite link.
    public var justJoined: String?
    /// The name friends see. Stored on this device.
    public var displayName: String {
        didSet { UserDefaults.standard.set(displayName, forKey: Self.nameKey) }
    }

    /// Opt-in: show my consistency streak to people in my competitions.
    public var sharesStreak: Bool {
        didSet { UserDefaults.standard.set(sharesStreak, forKey: Self.streakKey) }
    }

    @ObservationIgnored private let container: CKContainer?
    @ObservationIgnored private var lastUpload: Date = .distantPast

    static let nameKey = "friends.displayName"
    static let streakKey = "friends.sharesStreak"
    static let zonePrefix = "competition-"
    enum RecordType {
        static let competition = "Competition"
        static let score = "Score"
        static let profile = "Profile"
    }

    public init(containerID: String) {
        container = containerID.isEmpty ? nil : CKContainer(identifier: containerID)
        displayName = UserDefaults.standard.string(forKey: Self.nameKey) ?? ""
        sharesStreak = UserDefaults.standard.bool(forKey: Self.streakKey)
    }

    #if DEBUG
    @ObservationIgnored private var isExample = false
    /// Shows friends as available for screenshots, without an iCloud account.
    public func loadExample() {
        isExample = true
        status = .available
    }
    #endif

    public var hasName: Bool { !displayName.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: Loading

    public func refresh() async {
        #if DEBUG
        if isExample { return }
        #endif
        guard let c = container else { status = .unavailable("iCloud isn't configured for this build."); return }
        do {
            switch try await c.accountStatus() {
            case .available: status = .available
            case .noAccount: status = .noAccount
            case .restricted: status = .restricted
            case .temporarilyUnavailable: status = .unavailable("iCloud is temporarily unavailable.")
            default: status = .unavailable("Couldn't check your iCloud account.")
            }
            guard status == .available else { competitions = []; return }
            if myID == nil { myID = try await c.userRecordID().recordName }
            isLoading = true
            defer { isLoading = false }
            var out: [FriendCompetition] = []
            for (db, owner) in [(c.privateCloudDatabase, true), (c.sharedCloudDatabase, false)] {
                let zones = try await db.allRecordZones().filter { $0.zoneID.zoneName.hasPrefix(Self.zonePrefix) }
                for z in zones {
                    if let comp = try? await loadZone(z.zoneID, db: db, isOwner: owner) { out.append(comp) }
                }
            }
            competitions = out.sorted { $0.challenge.start == $1.challenge.start ? $0.challenge.title < $1.challenge.title : $0.challenge.start > $1.challenge.start }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func loadZone(_ zoneID: CKRecordZone.ID, db: CKDatabase, isOwner: Bool) async throws -> FriendCompetition? {
        var token: CKServerChangeToken?
        var records: [CKRecord] = []
        var more = true
        while more {
            let r = try await db.recordZoneChanges(inZoneWith: zoneID, since: token)
            for (_, result) in r.modificationResultsByID {
                if case .success(let mod) = result { records.append(mod.record) }
            }
            token = r.changeToken
            more = r.moreComing
        }
        guard let rec = records.first(where: { $0.recordType == RecordType.competition }),
              let challenge = Self.decodeChallenge(rec) else { return nil }
        var share = records.compactMap { $0 as? CKShare }.first
        if share == nil {
            share = try? await db.record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)) as? CKShare
        }
        let scores = records.filter { $0.recordType == RecordType.score }.compactMap(Self.decodeScore)
        return FriendCompetition(challenge: challenge, zoneName: zoneID.zoneName, ownerName: zoneID.ownerName,
                                 isOwner: isOwner, shareURL: share?.url, scores: scores,
                                 profiles: records.filter { $0.recordType == RecordType.profile }.compactMap(Self.decodeProfile))
    }

    // MARK: Create / join / leave

    public enum FriendsError: LocalizedError {
        case notAvailable, noShareLink
        public var errorDescription: String? {
            switch self {
            case .notAvailable: return "Sign in to iCloud to compete with friends."
            case .noShareLink: return "iCloud didn't return an invite link. Try again in a moment."
            }
        }
    }

    /// Creates the competition and its invite link (anyone with the link can join).
    public func create(_ challenge: Challenge) async throws -> FriendCompetition {
        guard let c = container, status == .available else { throw FriendsError.notAvailable }
        let zone = CKRecordZone(zoneName: Self.zonePrefix + challenge.id)
        _ = try await c.privateCloudDatabase.save(zone)
        let rec = CKRecord(recordType: RecordType.competition, recordID: CKRecord.ID(recordName: "competition", zoneID: zone.zoneID))
        Self.encode(challenge, createdBy: displayName, into: rec)
        let share = CKShare(recordZoneID: zone.zoneID)
        share[CKShare.SystemFieldKey.title] = challenge.title as CKRecordValue
        share.publicPermission = .readWrite
        let result = try await c.privateCloudDatabase.modifyRecords(saving: [rec, share], deleting: [])
        var url: URL?
        for (_, r) in result.saveResults {
            if case .success(let saved) = r, let s = saved as? CKShare { url = s.url }
        }
        guard url != nil else { throw FriendsError.noShareLink }
        let comp = FriendCompetition(challenge: challenge, zoneName: zone.zoneID.zoneName, ownerName: zone.zoneID.ownerName,
                                     isOwner: true, shareURL: url, scores: [])
        competitions.insert(comp, at: 0)
        return comp
    }

    /// Called when the user taps an invite link (scene delegate).
    public func accept(_ metadata: CKShare.Metadata) async {
        guard let c = container else { return }
        do {
            _ = try await c.accept(metadata)
            justJoined = (metadata.share[CKShare.SystemFieldKey.title] as? String) ?? "a competition"
            await refresh()
        } catch {
            lastError = "Couldn't join: \(error.localizedDescription)"
        }
    }

    /// Owner: ends the competition for everyone. Participant: leaves it.
    public func leave(_ comp: FriendCompetition) async throws {
        guard let c = container else { throw FriendsError.notAvailable }
        if !comp.isOwner { try await deleteMyRecords(in: comp) }
        let db = comp.isOwner ? c.privateCloudDatabase : c.sharedCloudDatabase
        _ = try await db.deleteRecordZone(withID: comp.zoneID)
        competitions.removeAll { $0.id == comp.id }
    }

    // MARK: Scores

    public func standings(_ comp: FriendCompetition, today: DayKey) -> [FriendStanding] {
        FriendLeaderboard.standings(comp.challenge, scores: comp.scores, myID: myID, today: today)
    }

    /// Uploads this device's recent daily values for every active competition.
    /// `values` computes them on-device (see ChallengeDataSource). Throttled to
    /// every 15 minutes unless forced.
    public func syncMyScores(today: DayKey, force: Bool = false,
                             values: (Challenge, [DayKey]) async -> [DayKey: Double]) async {
        guard status == .available, hasName, force || Date().timeIntervalSince(lastUpload) > 900 else { return }
        lastUpload = Date()
        for i in competitions.indices {
            var comp = competitions[i]
            // Keep uploading until the day after the end date (late watch syncs),
            // but stop once a race has been won.
            let raceWon = comp.challenge.rules.aggregation == .raceToTarget
                && standings(comp, today: today).contains { $0.reachedOn != nil }
            guard comp.challenge.start <= today, today <= comp.challenge.end.addingDays(1), !raceWon else { continue }
            let days = FriendLeaderboard.uploadDays(comp.challenge, today: today)
            let v = await values(comp.challenge, days)
            await uploadMine(for: &comp, values: v)
            if i < competitions.count, competitions[i].id == comp.id { competitions[i] = comp }
        }
    }

    private func uploadMine(for comp: inout FriendCompetition, values: [DayKey: Double]) async {
        guard let c = container, let me = myID, hasName, !values.isEmpty else { return }
        let db = comp.isOwner ? c.privateCloudDatabase : c.sharedCloudDatabase
        var recs: [CKRecord] = []
        var updated: [FriendScore] = []
        let now = Date()
        for (day, v) in values {
            if let e = comp.scores.first(where: { $0.participantID == me && $0.day == day }),
               abs(e.value - v) < 0.5, e.displayName == displayName { continue }
            let rec = CKRecord(recordType: RecordType.score, recordID: CKRecord.ID(recordName: "score-\(me)-\(day)", zoneID: comp.zoneID))
            rec["participantID"] = me as CKRecordValue
            rec["displayName"] = displayName as CKRecordValue
            rec["day"] = day.description as CKRecordValue
            rec["value"] = v as CKRecordValue
            rec["updatedAt"] = now as CKRecordValue
            recs.append(rec)
            updated.append(FriendScore(participantID: me, displayName: displayName, day: day, value: v, updatedAt: now))
        }
        guard !recs.isEmpty else { return }
        do {
            _ = try await db.modifyRecords(saving: recs, deleting: [], savePolicy: .allKeys, atomically: false)
            comp.scores.removeAll { s in s.participantID == me && updated.contains { $0.day == s.day } }
            comp.scores += updated
        } catch {
            lastError = "Couldn't upload your score: \(error.localizedDescription)"
        }
    }

    /// Publishes (or, when sharing is off, deletes) my streak in every
    /// competition I'm in. Does nothing when it is already up to date.
    public func syncMyStreak(_ streak: Int) async {
        guard status == .available, let c = container, let me = myID else { return }
        for comp in competitions {
            let mine = comp.streak(of: me)
            guard mine != (sharesStreak ? streak : nil) else { continue }
            let db = comp.isOwner ? c.privateCloudDatabase : c.sharedCloudDatabase
            let id = CKRecord.ID(recordName: "profile-\(me)", zoneID: comp.zoneID)
            do {
                if sharesStreak {
                    let rec = CKRecord(recordType: RecordType.profile, recordID: id)
                    rec["participantID"] = me as CKRecordValue
                    rec["streak"] = streak as CKRecordValue
                    _ = try await db.modifyRecords(saving: [rec], deleting: [], savePolicy: .allKeys)
                } else {
                    _ = try await db.modifyRecords(saving: [], deleting: [id])
                }
            } catch {
                lastError = "Couldn't update your streak: \(error.localizedDescription)"
                continue
            }
            // Look it up again: the list may have changed while we were waiting.
            guard let i = competitions.firstIndex(where: { $0.id == comp.id }) else { continue }
            competitions[i].profiles.removeAll { $0.participantID == me }
            if sharesStreak { competitions[i].profiles.append(FriendProfile(participantID: me, streak: streak)) }
        }
    }

    /// Ends the competitions I own and leaves the rest, removing what I shared.
    /// Throws if any of them couldn't be removed, so the caller can say so.
    public func leaveAll() async throws {
        lastError = nil
        await refresh()
        guard let c = container, status != .noAccount, status != .restricted else { return }
        if status != .available || lastError != nil {
            throw NSError(domain: "Friends", code: 1, userInfo: [NSLocalizedDescriptionKey: lastError ?? "iCloud isn't available right now"])
        }
        for comp in competitions { try await leave(comp) }
        // Any competition that couldn't be read above still has to go.
        for db in [c.privateCloudDatabase, c.sharedCloudDatabase] {
            for z in try await db.allRecordZones() where z.zoneID.zoneName.hasPrefix(Self.zonePrefix) {
                _ = try await db.deleteRecordZone(withID: z.zoneID)
            }
        }
    }

    /// Leaving a shared zone keeps the records I wrote, so remove them first.
    private func deleteMyRecords(in comp: FriendCompetition) async throws {
        guard let c = container, let me = myID else { return }
        var ids = comp.scores.filter { $0.participantID == me }
            .map { CKRecord.ID(recordName: "score-\(me)-\($0.day)", zoneID: comp.zoneID) }
        if comp.streak(of: me) != nil { ids.append(CKRecord.ID(recordName: "profile-\(me)", zoneID: comp.zoneID)) }
        guard !ids.isEmpty else { return }
        _ = try await c.sharedCloudDatabase.modifyRecords(saving: [], deleting: ids)
    }

    // MARK: Encoding

    static func encode(_ c: Challenge, createdBy: String, into r: CKRecord) {
        r["challengeID"] = c.id as CKRecordValue
        r["title"] = c.title as CKRecordValue
        r["metric"] = c.metric.rawValue as CKRecordValue
        r["start"] = c.start.description as CKRecordValue
        r["end"] = c.end.description as CKRecordValue
        r["aggregation"] = c.rules.aggregation.rawValue as CKRecordValue
        if let cap = c.rules.dailyCap { r["dailyCap"] = cap as CKRecordValue }
        if let t = c.rules.target { r["target"] = t as CKRecordValue }
        r["createdBy"] = createdBy as CKRecordValue
    }

    static func decodeChallenge(_ r: CKRecord) -> Challenge? {
        guard let id = r["challengeID"] as? String, let title = r["title"] as? String,
              let metric = (r["metric"] as? String).flatMap(ChallengeMetric.init(rawValue:)),
              let start = (r["start"] as? String).flatMap(DayKey.init(string:)),
              let end = (r["end"] as? String).flatMap(DayKey.init(string:)),
              let agg = (r["aggregation"] as? String).flatMap(ChallengeRules.Aggregation.init(rawValue:)) else { return nil }
        return Challenge(id: id, title: title, kind: .friends, metric: metric, start: start, end: end,
                         rules: ChallengeRules(aggregation: agg, dailyCap: r["dailyCap"] as? Double, target: r["target"] as? Double))
    }

    static func decodeProfile(_ r: CKRecord) -> FriendProfile? {
        guard let pid = r["participantID"] as? String, let streak = r["streak"] as? Int else { return nil }
        return FriendProfile(participantID: pid, streak: streak)
    }

    static func decodeScore(_ r: CKRecord) -> FriendScore? {
        guard let pid = r["participantID"] as? String, let day = (r["day"] as? String).flatMap(DayKey.init(string:)),
              let value = r["value"] as? Double else { return nil }
        return FriendScore(participantID: pid, displayName: (r["displayName"] as? String) ?? "Friend", day: day, value: value,
                           updatedAt: (r["updatedAt"] as? Date) ?? r.modificationDate ?? .distantPast)
    }
}
