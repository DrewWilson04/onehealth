import Foundation

/// One exercise inside a logged workout.
public struct GymExercise: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var sets: Int
    public var reps: Int?
    public var weightKg: Double?
    /// Cardio pieces ("20 min on the bike").
    public var minutes: Double?
    public var distanceMeters: Double?
    public var muscles: [Muscle]

    public init(id: UUID = UUID(), name: String, sets: Int = 1, reps: Int? = nil, weightKg: Double? = nil,
                minutes: Double? = nil, distanceMeters: Double? = nil, muscles: [Muscle]) {
        self.id = id
        self.name = name
        self.sets = sets
        self.reps = reps
        self.weightKg = weightKg
        self.minutes = minutes
        self.distanceMeters = distanceMeters
        self.muscles = muscles
    }

    public var isCardio: Bool { minutes != nil || distanceMeters != nil }
}

/// A workout as the Gym tab sees it.
public struct GymWorkout: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var name: String
    public var durationMinutes: Double?
    public var exercises: [GymExercise]
    /// The matching Apple Health workout, so it isn't listed twice.
    public var healthKitID: String?
    /// Example data the user can load to explore the tab.
    public var isSample: Bool

    public init(id: UUID = UUID(), date: Date, name: String, durationMinutes: Double? = nil, exercises: [GymExercise],
                healthKitID: String? = nil, isSample: Bool = false) {
        self.id = id
        self.date = date
        self.name = name
        self.durationMinutes = durationMinutes
        self.exercises = exercises
        self.healthKitID = healthKitID
        self.isSample = isSample
    }

    /// Muscles trained, in exercise order, without repeats.
    public var muscles: [Muscle] {
        var seen = Set<Muscle>()
        return exercises.flatMap(\.muscles).filter { seen.insert($0).inserted }
    }

    public var setCount: Int { exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets } }
}

/// Muscle recovery derived from a list of workouts. One simple rule for every
/// muscle (recovered after 72 h); an estimate, not a measurement.
public struct GymRecovery: Sendable {
    public struct LastHit: Sendable, Hashable {
        public var date: Date
        public var workoutName: String
        public var exercises: [GymExercise]
    }

    public let now: Date
    private let hits: [Muscle: LastHit]

    public init(workouts: [GymWorkout], now: Date = Date()) {
        self.now = now
        var h: [Muscle: LastHit] = [:]
        for w in workouts.sorted(by: { $0.date > $1.date }) where w.date <= now {
            for m in w.muscles where h[m] == nil {
                h[m] = LastHit(date: w.date, workoutName: w.name, exercises: w.exercises.filter { $0.muscles.contains(m) })
            }
        }
        hits = h
    }

    public func lastHit(_ m: Muscle) -> LastHit? { hits[m] }

    public func lastHit(_ g: MuscleGroup) -> LastHit? {
        g.muscles.compactMap { hits[$0] }.max { $0.date < $1.date }
    }

    public func status(_ m: Muscle) -> RecoveryStatus {
        RecoveryStatus(hoursSince: hits[m].map { now.timeIntervalSince($0.date) / 3600 })
    }

    public var statuses: [Muscle: RecoveryStatus] {
        Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, status($0)) })
    }

    /// The status most of a group's parts share (ties go to the least
    /// recovered), labelled "2 of 3 ready" when mixed.
    public func summary(_ g: MuscleGroup) -> (status: RecoveryStatus, label: String) {
        let all = g.muscles.map(status)
        let counts = Dictionary(grouping: all, by: { $0 }).mapValues(\.count)
        let major = counts.max { a, b in a.value == b.value ? a.key < b.key : a.value < b.value }?.key ?? .ready
        let ready = counts[.ready] ?? 0
        return (major, ready > 0 && ready < all.count ? "\(ready) of \(all.count) ready" : major.label)
    }

    /// When the muscle counts as recovered; nil if it already does.
    public func readyDate(_ m: Muscle) -> Date? {
        guard let hit = hits[m] else { return nil }
        let d = hit.date.addingTimeInterval(RecoveryStatus.recoveryHours * 3600)
        return d > now ? d : nil
    }

    /// Best group to train today: mostly recovered, trained longest ago.
    /// Nil until something has been logged.
    public func suggestedGroup() -> MuscleGroup? {
        MuscleGroup.allCases
            .filter { g in Double(g.muscles.filter { status($0) == .ready }.count) / Double(g.muscles.count) > 0.6 }
            .compactMap { g in lastHit(g).map { _ in (g, g.muscles.compactMap { hits[$0]?.date }.min() ?? .distantPast) } }
            .min { $0.1 < $1.1 }?.0
    }

    /// Muscles worked by a cardio workout recorded elsewhere (e.g. the Watch).
    public static func muscles(forActivity type: String) -> [Muscle] {
        switch type {
        case "running", "hiking": return [.calves]
        case "cycling": return [.quads]
        case "rowing": return [.lats, .quads]
        default: return []
        }
    }
}
