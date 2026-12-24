import Foundation

/// How many notifications the user wants.
public enum NotificationLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case off, few, lots
    public var id: String { rawValue }
}

/// What the evening summary can mention. Nil means there's no data for it.
public struct SummaryNumbers: Sendable, Equatable {
    public var steps: Double?
    public var exerciseMinutes: Double?
    /// Last night, or the nightly average for a week.
    public var sleepMinutes: Double?
    /// Days with a workout: 0 or 1 for a single day.
    public var workoutDays: Int
    /// Days that counted for the streak: 0 or 1 for a single day.
    public var goalDays: Int
    public var streak: Int

    public init(steps: Double? = nil, exerciseMinutes: Double? = nil, sleepMinutes: Double? = nil, workoutDays: Int = 0, goalDays: Int = 0, streak: Int = 0) {
        self.steps = steps
        self.exerciseMinutes = exerciseMinutes
        self.sleepMinutes = sleepMinutes
        self.workoutDays = workoutDays
        self.goalDays = goalDays
        self.streak = streak
    }

    var isEmpty: Bool { (steps ?? 0) <= 0 && (exerciseMinutes ?? 0) <= 0 && workoutDays == 0 }
}

public struct PlannedNotification: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable { case morning, nudge, evening }
    public var id: String
    public var kind: Kind
    public var day: DayKey
    /// Minutes after midnight, in whatever time zone the phone is in.
    public var minute: Int
    public var title: String
    public var body: String
}

/// Works out the next week of notifications. The same inputs always give the
/// same plan, so replanning when health data changes never moves or repeats one.
public enum NotificationPlan {
    /// iOS keeps at most 64 waiting per app: 7 days of 6 stays under that.
    public static let daysAhead = 7
    public static let nudgesPerDay = 4
    public static let morningRange = 4 * 60 ... 11 * 60 + 30
    public static let eveningRange = 17 * 60 ... 23 * 60
    /// Numbers older than this would be misleading by evening.
    static let freshMinutes = 3 * 60

    public static func make(level: NotificationLevel, today: DayKey, nowMinute: Int, morning: Int, evening: Int, name: String,
                            seed: UInt64, day: SummaryNumbers?, week: SummaryNumbers?) -> [PlannedNotification] {
        guard level != .off else { return [] }
        let morning = min(max(morning, morningRange.lowerBound), morningRange.upperBound)
        let evening = min(max(evening, eveningRange.lowerBound), eveningRange.upperBound)
        var out: [PlannedNotification] = []
        for ahead in 0..<daysAhead {
            let d = today.addingDays(ahead), n = d.julianDay
            func add(_ kind: PlannedNotification.Kind, _ part: Int, _ minute: Int, _ title: String, _ body: String) {
                guard ahead > 0 || minute > nowMinute else { return }
                out.append(.init(id: "plan-\(d)-\(kind.rawValue)-\(part)", kind: kind, day: d, minute: minute, title: title, body: body))
            }
            add(.morning, 0, morning, name.isEmpty ? "Good morning" : "Good morning, \(name)", pick(NotificationMessages.morning, n, seed))
            if level == .lots {
                // One at a random time in each part of the day.
                let start = morning + 60, width = (evening - 60 - start) / nudgesPerDay
                for i in 0..<nudgesPerDay {
                    var g = SeededGenerator(seed: seed &+ UInt64(n * nudgesPerDay + i) &* 7919)
                    let at = start + width * i + Int(g.next() % UInt64(max(1, width - 20)))
                    let m = pick(NotificationMessages.nudges, n * nudgesPerDay + i, seed &+ 1)
                    add(.nudge, i, at, m.title, m.body)
                }
            }
            let fresh = ahead == 0 && evening - nowMinute <= freshMinutes
            let s = isSaturday(d) ? weekSummary(fresh ? week : nil) : daySummary(fresh ? day : nil)
            add(.evening, 0, evening, s.title, s.body)
        }
        return out
    }

    static func isSaturday(_ d: DayKey) -> Bool { d.julianDay % 7 == 5 }

    /// Sunday through the given day.
    public static func weekStart(_ d: DayKey) -> DayKey { d.addingDays(-((d.julianDay + 1) % 7)) }

    static func daySummary(_ s: SummaryNumbers?) -> (title: String, body: String) {
        guard let s, !s.isEmpty else { return ("Your day in review", "See how today went, then get some rest. Tomorrow is yours.") }
        var parts = numbers(s)
        if s.workoutDays > 0 { parts.append("workout done") }
        let end = s.goalDays > 0 ? (s.streak > 1 ? "That's \(s.streak) days in a row." : "You hit your goal.") : "Tomorrow is a fresh start."
        return (s.goalDays > 0 ? "You showed up today" : "Your day in review", "\(sentence(parts)) \(end)")
    }

    static func weekSummary(_ s: SummaryNumbers?) -> (title: String, body: String) {
        guard let s, !s.isEmpty else { return ("Your week in review", "Take a minute to look back at your week, and pick one thing to build on.") }
        var parts = numbers(s)
        if s.workoutDays > 0 { parts.append("\(s.workoutDays) workout \(s.workoutDays == 1 ? "day" : "days")") }
        if let m = s.sleepMinutes, m > 0 { parts.append("\(Int(m) / 60)h \(Int(m) % 60)m average sleep") }
        let end = s.goalDays > 0 ? "You hit your goal on \(s.goalDays) of 7 days." : "A new week starts tomorrow."
        return ("Your week in review", "\(sentence(parts)) \(end)")
    }

    private static func numbers(_ s: SummaryNumbers) -> [String] {
        var out: [String] = []
        if let v = s.steps, v > 0 { out.append("\(FormatToken.grouped(Int(v.rounded()))) steps") }
        if let v = s.exerciseMinutes, v >= 1 { out.append("\(FormatToken.grouped(Int(v.rounded()))) exercise minutes") }
        return out
    }

    private static func sentence(_ parts: [String]) -> String {
        let s = parts.joined(separator: ", ")
        return s.prefix(1).uppercased() + s.dropFirst() + "."
    }

    /// Goes through the whole list in a shuffled order before repeating any.
    static func pick<T>(_ list: [T], _ n: Int, _ seed: UInt64) -> T {
        let cycle = n / list.count, i = n % list.count
        let now = order(list.count, seed, cycle)
        // Don't let a new round open with the message that closed the last one.
        if i <= 1, list.count > 2, order(list.count, seed, cycle - 1).last == now[0] { return list[now[1 - i]] }
        return list[now[i]]
    }

    private static func order(_ count: Int, _ seed: UInt64, _ cycle: Int) -> [Int] {
        var g = SeededGenerator(seed: seed &+ UInt64(bitPattern: Int64(cycle)) &* 104_729)
        var a = Array(0..<count)
        for i in stride(from: count - 1, to: 0, by: -1) { a.swapAt(i, Int(g.next() % UInt64(i + 1))) }
        return a
    }
}

/// SplitMix64: random-looking, but the same every time for a seed.
struct SeededGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
