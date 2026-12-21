import Foundation

/// One participant's value for one day of a friends competition. This is the
/// ONLY data shared with other participants: a display name, a day and a
/// single number for the competition's metric — never raw health samples,
/// sources or devices. Values are computed on-device from measured data only
/// (manual entries and estimated values are excluded).
public struct FriendScore: Codable, Sendable, Hashable {
    public var participantID: String
    public var displayName: String
    public var day: DayKey
    public var value: Double
    public var updatedAt: Date

    public init(participantID: String, displayName: String, day: DayKey, value: Double, updatedAt: Date) {
        self.participantID = participantID
        self.displayName = displayName
        self.day = day
        self.value = value
        self.updatedAt = updatedAt
    }
}

public struct FriendStanding: Codable, Sendable, Hashable, Identifiable {
    public var id: String { participantID }
    public var participantID: String
    public var displayName: String
    /// Total / average / best day / days-hit, per the competition's rule.
    public var score: Double
    public var rank: Int
    public var isMe: Bool
    /// Race only: the day this participant reached the target.
    public var reachedOn: DayKey?
    /// Race and days-meeting-goal: 0…1 progress toward the target.
    public var progress: Double?
}

public enum FriendLeaderboard {
    /// Builds standings from everyone's uploaded daily values. If a day was
    /// uploaded more than once, the most recent upload wins.
    public static func standings(_ c: Challenge, scores: [FriendScore], myID: String?, today: DayKey) -> [FriendStanding] {
        var latest: [String: [DayKey: FriendScore]] = [:]
        for s in scores where s.day >= c.start && s.day <= c.end {
            if let e = latest[s.participantID]?[s.day], e.updatedAt >= s.updatedAt { continue }
            latest[s.participantID, default: [:]][s.day] = s
        }
        struct Row { let id: String; let name: String; let score: Double; let reached: DayKey?; let progress: Double? }
        let rows: [Row] = latest.map { id, days in
            let name = days.values.max { $0.updatedAt < $1.updatedAt }?.displayName ?? "Friend"
            let daily = days.mapValues(\.value)
            let total = ChallengeScoring.total(c, daily: daily, through: today)
            let reached = ChallengeScoring.reachedTargetOn(c, daily: daily, through: today)
            var progress: Double?
            if let t = c.rules.target, t > 0 {
                switch c.rules.aggregation {
                case .raceToTarget: progress = min(1, total / t)
                case .daysMeetingGoal: progress = min(1, total / Double(max(1, c.lengthDays)))
                default: break
                }
            }
            return Row(id: id, name: name, score: total, reached: reached, progress: progress)
        }
        // Race: everyone who reached the target ranks first, earliest day first.
        let sorted = rows.sorted { a, b in
            if c.rules.aggregation == .raceToTarget {
                switch (a.reached, b.reached) {
                case let (x?, y?) where x != y: return x < y
                case (.some, .none): return true
                case (.none, .some): return false
                default: break
                }
            }
            return a.score == b.score ? a.id < b.id : a.score > b.score
        }
        var out: [FriendStanding] = []
        for (i, r) in sorted.enumerated() {
            var rank = i + 1
            if let prev = out.last, let pr = sorted[safe: i - 1], pr.score == r.score, pr.reached == r.reached { rank = prev.rank }
            out.append(FriendStanding(participantID: r.id, displayName: r.name, score: r.score, rank: rank,
                                      isMe: r.id == myID, reachedOn: r.reached, progress: r.progress))
        }
        return out
    }

    /// A competition is over after its end date, or as soon as someone wins a race.
    public static func isFinished(_ c: Challenge, standings: [FriendStanding], today: DayKey) -> Bool {
        if today > c.end { return true }
        return c.rules.aggregation == .raceToTarget && standings.contains { $0.reachedOn != nil }
    }

    /// Winners once finished (several on a tie), else empty.
    public static func winners(_ c: Challenge, standings: [FriendStanding], today: DayKey) -> [FriendStanding] {
        guard isFinished(c, standings: standings, today: today) else { return [] }
        return standings.filter { $0.rank == 1 }
    }

    /// Days this device should (re-)upload: from the start (or 7 days ago,
    /// whichever is later) through today, capped at the end date. Earlier days
    /// are re-sent so late-syncing devices (watch worn later) still count.
    public static func uploadDays(_ c: Challenge, today: DayKey) -> [DayKey] {
        let from = max(c.start, today.addingDays(-7))
        let to = min(today, c.end)
        return DayKey.range(from, through: to)
    }

    /// Plain-language rule, e.g. "First to 100,000 steps wins".
    public static func ruleDescription(_ c: Challenge) -> String {
        let unit = c.metric.unitLabel
        let t = c.rules.target.map { FormatToken.grouped(Int(c.metric.toDisplay($0).rounded())) } ?? "—"
        switch c.rules.aggregation {
        case .total: return "Most \(c.metric.title.lowercased()) in total wins"
        case .dailyAverage: return "Best daily average of \(c.metric.title.lowercased()) wins"
        case .bestDay: return "Best single day of \(c.metric.title.lowercased()) wins"
        case .raceToTarget: return "First to \(t) \(unit) wins"
        case .daysMeetingGoal: return "Most days with \(t)+ \(unit) wins"
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
