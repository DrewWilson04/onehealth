import Foundation

/// One exercise inside a logged workout.
public struct GymExercise: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var sets: Int
    public var reps: Int?
    public var weightKg: Double?
    /// Set when the user said what they used. See `shownEquipment`.
    public var equipment: Equipment?
    /// Cardio pieces ("20 min on the bike").
    public var minutes: Double?
    public var distanceMeters: Double?
    /// Seconds per set, for planks and other holds.
    public var holdSeconds: Int?
    /// Main target first.
    public var muscles: [Muscle]

    public init(id: UUID = UUID(), name: String, sets: Int = 1, reps: Int? = nil, weightKg: Double? = nil,
                minutes: Double? = nil, distanceMeters: Double? = nil, holdSeconds: Int? = nil, equipment: Equipment? = nil, muscles: [Muscle]) {
        self.id = id
        self.name = name
        self.sets = sets
        self.reps = reps
        self.weightKg = weightKg
        self.minutes = minutes
        self.distanceMeters = distanceMeters
        self.holdSeconds = holdSeconds
        self.equipment = equipment
        self.muscles = muscles
    }

    public var isCardio: Bool { minutes != nil || distanceMeters != nil }
    public var shownEquipment: Equipment? { equipment ?? Equipment.usual(for: name) }
}

/// A workout as the Gym tab sees it. New fields are optional so workouts saved
/// by earlier versions still load.
public struct GymWorkout: Codable, Hashable, Sendable, Identifiable {
    /// Top of the "how hard was it" scale; 1 is the bottom.
    public static let maxRating = 11

    public var id: UUID
    public var date: Date
    public var name: String
    public var durationMinutes: Double?
    public var exercises: [GymExercise]
    /// The matching Apple Health workout, so it isn't listed twice.
    public var healthKitID: String?
    /// Other recordings of the same workout (e.g. Watch and Garmin).
    public var duplicateIDs: [String]?
    /// Example data the user can load to explore the tab.
    public var isSample: Bool

    /// How hard it felt, 1 (very easy) to 11 (all out).
    public var rating: Int?
    public var notes: String?
    public var activityType: String?
    public var energyKcal: Double?
    public var averageHeartRate: Double?
    /// App or device that recorded it, e.g. "Garmin Connect".
    public var sourceName: String?
    /// True when another app or device recorded it.
    public var recordedElsewhere: Bool?

    /// Sets are still being added. See `GymWorkout+Session`.
    public var inProgress: Bool?
    public var lastSetAt: Date?
    /// What to do in a live workout started from a split.
    public var plan: [GymExercise]?
    public var lastExerciseID: UUID?
    /// Logged live here, so a watch's recording of it joins it whenever it arrives.
    public var awaitsRecording: Bool?
    /// The workouts this one was made from, so they can be separated again.
    public var mergedFrom: [GymWorkout]?

    public init(id: UUID = UUID(), date: Date, name: String, durationMinutes: Double? = nil, exercises: [GymExercise],
                healthKitID: String? = nil, isSample: Bool = false, rating: Int? = nil, notes: String? = nil,
                activityType: String? = nil) {
        self.id = id
        self.date = date
        self.name = name
        self.durationMinutes = durationMinutes
        self.exercises = exercises
        self.healthKitID = healthKitID
        self.isSample = isSample
        self.rating = rating
        self.notes = notes
        self.activityType = activityType
    }

    /// Muscles trained, in exercise order, without repeats.
    public var muscles: [Muscle] {
        var seen = Set<Muscle>()
        return exercises.flatMap(\.muscles).filter { seen.insert($0).inserted }
    }

    public var strength: [GymExercise] { exercises.filter { !$0.isCardio } }
    public var cardio: [GymExercise] { exercises.filter(\.isCardio) }
    public var setCount: Int { strength.reduce(0) { $0 + $1.sets } }
    public var distanceMeters: Double? { cardio.compactMap(\.distanceMeters).max() }

    /// Sets × reps × weight, for exercises that have all three.
    public var volumeKg: Double {
        strength.reduce(0) { $0 + Double($1.sets * ($1.reps ?? 0)) * ($1.weightKg ?? 0) }
    }

    /// Sets that worked a muscle. The first muscle an exercise lists is its main
    /// target and gets full sets; helpers get half.
    public func sets(for m: Muscle) -> Double {
        strength.reduce(0) { total, e in
            guard let i = e.muscles.firstIndex(of: m) else { return total }
            return total + Double(e.sets) * (i == 0 ? 1 : 0.5)
        }
    }

    /// 0…1: how much of this workout went to a muscle, against its busiest one.
    /// Cardio counts as light work.
    public func focus(_ m: Muscle) -> Double {
        func load(_ x: Muscle) -> Double { sets(for: x) + (cardio.contains { $0.muscles.contains(x) } ? 1 : 0) }
        let top = muscles.map(load).max() ?? 0
        return top > 0 ? load(m) / top : 0
    }

    /// Recorded by another app or device and still missing what only the user knows.
    public var needsDetails: Bool {
        recordedElsewhere == true && !isSample && rating == nil && (notes ?? "").isEmpty && strength.isEmpty
    }

    /// Copies what Apple Health knows into a workout the user added details to.
    public mutating func takeStats(from h: GymWorkout) {
        energyKcal = h.energyKcal ?? energyKcal
        averageHeartRate = h.averageHeartRate ?? averageHeartRate
        activityType = activityType ?? h.activityType
        sourceName = h.sourceName ?? sourceName
        // Merged with a recording: stays that way even if Apple Health still has our copy.
        if recordedElsewhere != true { recordedElsewhere = h.recordedElsewhere }
        durationMinutes = durationMinutes ?? h.durationMinutes
        // Keeps ids the user merged in, which Apple Health knows nothing about.
        var ids = (duplicateIDs ?? []).filter { $0 != healthKitID }
        for id in h.allHealthIDs where id != healthKitID && !ids.contains(id) { ids.append(id) }
        duplicateIDs = ids.isEmpty ? nil : ids
    }

    public var allHealthIDs: [String] { [healthKitID].compactMap { $0 } + (duplicateIDs ?? []) }
}

/// Muscle recovery derived from a list of workouts, using `RecoveryModel`.
/// An estimate, not a measurement.
public struct GymRecovery: Sendable {
    public struct LastHit: Sendable, Hashable {
        public var date: Date
        public var workoutName: String
        public var exercises: [GymExercise]
    }
    private struct State: Sendable {
        var last: LastHit
        /// Latest time any recent workout says this muscle is recovered.
        var ready: Date
        /// Recovery time of the workout that decides `ready`.
        var hours: Double
        var status: RecoveryStatus
    }

    public let now: Date
    private let states: [Muscle: State]

    public init(workouts: [GymWorkout], now: Date = Date()) {
        self.now = now
        var out: [Muscle: State] = [:]
        for w in workouts.sorted(by: { $0.date > $1.date }) where w.date <= now {
            for m in w.muscles {
                let hours = RecoveryModel.hours(for: m, in: w)
                let ready = w.date.addingTimeInterval(hours * 3600)
                let status = RecoveryStatus(progress: now.timeIntervalSince(w.date) / (hours * 3600))
                guard var s = out[m] else {
                    let hit = LastHit(date: w.date, workoutName: w.name, exercises: w.exercises.filter { $0.muscles.contains(m) })
                    out[m] = State(last: hit, ready: ready, hours: hours, status: status)
                    continue
                }
                // A hard day can outlast the light one after it.
                if ready > s.ready { s.ready = ready; s.hours = hours }
                s.status = max(s.status, status)
                out[m] = s
            }
        }
        for m in Self.overworked(workouts, now: now) { out[m]?.status = .overworked }
        states = out
    }

    /// Muscles lifted again while they were still red, for as long as they
    /// stay red. Cardio doesn't count: an easy walk after leg day is fine.
    private static func overworked(_ workouts: [GymWorkout], now: Date) -> Set<Muscle> {
        // One stretch of red: when it began, when it ends, and whether another session fell inside it.
        var red: [Muscle: (start: Date, end: Date, again: Bool)] = [:]
        for w in workouts.sorted(by: { $0.date < $1.date }) where w.date <= now {
            for m in w.muscles where w.sets(for: m) > 0 {
                let end = w.date.addingTimeInterval(RecoveryModel.hours(for: m, in: w) * 3600 / 3)
                guard let r = red[m], w.date < r.end else {
                    red[m] = (w.date, end, false)
                    continue
                }
                let again = r.again || w.date.timeIntervalSince(r.start) >= RecoveryModel.sameSessionHours * 3600
                red[m] = (r.start, max(r.end, end), again)
            }
        }
        return Set(red.filter { $0.value.again && now < $0.value.end }.keys)
    }

    public var isEmpty: Bool { states.isEmpty }

    public func lastHit(_ m: Muscle) -> LastHit? { states[m]?.last }

    public func lastHit(_ g: MuscleGroup) -> LastHit? {
        g.muscles.compactMap { states[$0]?.last }.max { $0.date < $1.date }
    }

    public func status(_ m: Muscle) -> RecoveryStatus { states[m]?.status ?? .ready }

    /// Estimated recovery time for the workout this muscle is recovering from.
    public func recoveryHours(_ m: Muscle) -> Double? { states[m]?.hours }

    public var statuses: [Muscle: RecoveryStatus] {
        Dictionary(uniqueKeysWithValues: Muscle.allCases.map { ($0, status($0)) })
    }

    /// The status most of a group's parts share (ties go to the least
    /// recovered), labelled "2 of 3 ready" when mixed. Overworked parts always show.
    public func summary(_ g: MuscleGroup) -> (status: RecoveryStatus, label: String) {
        let all = g.muscles.map(status)
        let over = all.filter { $0 == .overworked }.count
        if over > 0 { return (.overworked, over < all.count ? "\(over) of \(all.count) overworked" : RecoveryStatus.overworked.label) }
        let counts = Dictionary(grouping: all, by: { $0 }).mapValues(\.count)
        let major = counts.max { a, b in a.value == b.value ? a.key < b.key : a.value < b.value }?.key ?? .ready
        let ready = counts[.ready] ?? 0
        return (major, ready > 0 && ready < all.count ? "\(ready) of \(all.count) ready" : major.label)
    }

    /// When the muscle counts as recovered; nil if it already does.
    public func readyDate(_ m: Muscle) -> Date? {
        guard let d = states[m]?.ready, d > now else { return nil }
        return d
    }

    public func readyMuscles(_ g: MuscleGroup) -> [Muscle] { g.muscles.filter { status($0) == .ready } }

    /// Groups that are mostly recovered with no part just trained (so chest
    /// isn't "ready" hours after a bench press). The one trained longest ago
    /// comes first; groups never logged go last. Empty until something is logged.
    public func readyGroups() -> [MuscleGroup] {
        guard !isEmpty else { return [] }
        let ready = MuscleGroup.allCases.filter { g in
            Double(readyMuscles(g).count) / Double(g.muscles.count) > 0.6 && !g.muscles.contains { status($0) >= .justTrained }
        }
        func oldest(_ g: MuscleGroup) -> Date { g.muscles.compactMap { states[$0]?.last.date }.min() ?? .distantFuture }
        let order = MuscleGroup.allCases
        return ready.sorted { a, b in
            let (x, y) = (oldest(a), oldest(b))
            return x == y ? order.firstIndex(of: a)! < order.firstIndex(of: b)! : x < y
        }
    }

    /// Best group to train today, if any.
    public func suggestedGroup() -> MuscleGroup? { readyGroups().first }

    /// The next group to be fully recovered, and when.
    public func nextReady() -> (group: MuscleGroup, date: Date)? {
        let ready = Set(readyGroups())
        return MuscleGroup.allCases.filter { !ready.contains($0) }.compactMap { g -> (group: MuscleGroup, date: Date)? in
            g.muscles.compactMap(readyDate).max().map { (g, $0) }
        }.min { $0.date < $1.date }
    }

    /// Muscles worked by a cardio workout recorded elsewhere (e.g. the Watch).
    public static func muscles(forActivity type: String) -> [Muscle] { CardioLibrary.muscles(forActivity: type) }
}
