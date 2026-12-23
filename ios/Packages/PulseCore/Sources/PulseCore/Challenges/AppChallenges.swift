import Foundation

/// A challenge set by the app itself: the same for everyone, tracked only on
/// this device. Nothing is uploaded and there is no leaderboard.
public struct AppChallenge: Identifiable, Hashable, Sendable {
    public enum Measure: Hashable, Sendable {
        /// Days with at least this many steps.
        case stepDays(Double)
        case steps, exerciseMinutes, flights, distanceMeters
        /// Nights with at least this many minutes asleep.
        case sleepNights(Double)
        case workouts, muscleGroups
    }
    public var id: String
    public var title: String
    public var detail: String
    public var symbol: String
    public var measure: Measure
    public var target: Double
    public var start: DayKey
    public var end: DayKey
    public var isMonthly: Bool

    /// What the daily numbers come from.
    public struct Inputs: Sendable {
        public var steps: [DayKey: Double] = [:]
        public var exerciseMinutes: [DayKey: Double] = [:]
        public var flights: [DayKey: Double] = [:]
        public var distanceMeters: [DayKey: Double] = [:]
        public var sleepMinutes: [DayKey: Double] = [:]
        public var workouts: [DayKey: Int] = [:]
        public var muscleGroups: [DayKey: Set<MuscleGroup>] = [:]
        public init() {}
    }

    public func value(_ i: Inputs) -> Double {
        func sum(_ d: [DayKey: Double]) -> Double { d.filter { contains($0.key) }.values.reduce(0, +) }
        func days(_ d: [DayKey: Double], atLeast t: Double) -> Double { Double(d.filter { contains($0.key) && $0.value >= t }.count) }
        switch measure {
        case .stepDays(let t): return days(i.steps, atLeast: t)
        case .steps: return sum(i.steps)
        case .exerciseMinutes: return sum(i.exerciseMinutes)
        case .flights: return sum(i.flights)
        case .distanceMeters: return sum(i.distanceMeters)
        case .sleepNights(let t): return days(i.sleepMinutes, atLeast: t)
        case .workouts: return Double(i.workouts.filter { contains($0.key) }.values.reduce(0, +))
        case .muscleGroups: return Double(i.muscleGroups.filter { contains($0.key) }.values.reduce(into: Set()) { $0.formUnion($1) }.count)
        }
    }

    public func isDone(_ i: Inputs) -> Bool { value(i) >= target }
    private func contains(_ d: DayKey) -> Bool { d >= start && d <= end }
}

public enum AppChallenges {
    private typealias Template = (key: String, title: String, detail: String, symbol: String, measure: AppChallenge.Measure, target: Double)

    private static let moving: [Template] = [
        ("steps10k", "10K club", "Walk 10,000 steps on 5 days", "figure.walk", .stepDays(10_000), 5),
        ("climb", "Take the stairs", "Climb 50 flights", "figure.stairs", .flights, 50),
        ("steps60k", "Step it up", "Walk 60,000 steps", "shoeprints.fill", .steps, 60_000),
    ]
    private static let training: [Template] = [
        ("groups", "Hit everything", "Train all 6 muscle groups", "figure.strengthtraining.traditional", .muscleGroups, 6),
        ("workouts", "Three for three", "Log 3 workouts", "dumbbell.fill", .workouts, 3),
    ]
    private static let health: [Template] = [
        ("minutes", "150 minutes", "Get 150 minutes of exercise", "bolt.fill", .exerciseMinutes, 150),
        ("sleep", "Well rested", "Sleep 7 hours or more on 5 nights", "bed.double.fill", .sleepNights(420), 5),
    ]
    private static let monthly: [Template] = [
        ("m-workouts", "Dirty dozen", "Log 12 workouts", "dumbbell.fill", .workouts, 12),
        ("m-distance", "100K month", "Cover 100 km on foot", "map.fill", .distanceMeters, 100_000),
        ("m-steps", "Quarter million", "Walk 250,000 steps", "figure.walk", .steps, 250_000),
        ("m-minutes", "Ten hours", "Get 600 minutes of exercise", "bolt.fill", .exerciseMinutes, 600),
    ]

    /// Three for the week containing `day`, Monday to Sunday.
    public static func weekly(_ day: DayKey) -> [AppChallenge] {
        let start = day.weekStart, week = start.julianDay / 7
        return [moving, training, health].map { pool in
            make(pool[week % pool.count], start: start, end: start.addingDays(6), monthly: false)
        }
    }

    /// One for the calendar month containing `day`.
    public static func monthly(_ day: DayKey) -> AppChallenge {
        let start = day.monthStart
        let next = day.month == 12 ? DayKey(year: day.year + 1, month: 1, day: 1) : DayKey(year: day.year, month: day.month + 1, day: 1)
        return make(monthly[(day.year * 12 + day.month) % monthly.count], start: start, end: next.addingDays(-1), monthly: true)
    }

    private static func make(_ t: Template, start: DayKey, end: DayKey, monthly: Bool) -> AppChallenge {
        AppChallenge(id: "\(t.key)-\(start)", title: t.title, detail: t.detail, symbol: t.symbol, measure: t.measure,
                     target: t.target, start: start, end: end, isMonthly: monthly)
    }
}
