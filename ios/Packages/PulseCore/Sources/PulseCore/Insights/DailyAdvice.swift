import Foundation

/// "For you today": up to three plain suggestions from today's data. General
/// fitness information, never medical advice.
public struct DailyAdvice: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case train, rest, logWorkout, walk, stepsDone, bedtime }
    public var kind: Kind
    public var title: String
    public var detail: String
    public var id: String { kind.rawValue }

    public struct Input: Sendable {
        public var recovery: GymRecovery
        public var readiness: Double?
        public var steps: Double?
        public var stepGoal: Double
        public var sleepGoalMinutes: Double
        /// Recent wake-up times (one per night), any order.
        public var wakeTimes: [Date]

        public init(recovery: GymRecovery, readiness: Double?, steps: Double?, stepGoal: Double, sleepGoalMinutes: Double, wakeTimes: [Date]) {
            self.recovery = recovery
            self.readiness = readiness
            self.steps = steps
            self.stepGoal = stepGoal
            self.sleepGoalMinutes = sleepGoalMinutes
            self.wakeTimes = wakeTimes
        }
    }

    public static func make(_ i: Input, calendar: Calendar, timeText: (Int) -> String) -> [DailyAdvice] {
        [training(i), walking(i), bedtime(i, calendar: calendar, timeText: timeText)].compactMap { $0 }
    }

    private static func training(_ i: Input) -> DailyAdvice {
        if let r = i.readiness, r < 34 {
            return DailyAdvice(kind: .rest, title: "Take it easy today", detail: "Your readiness is low. An easy walk or a rest day will help you bounce back.")
        }
        guard !i.recovery.isEmpty else {
            return DailyAdvice(kind: .logWorkout, title: "Log your first workout", detail: "Once you do, you'll see which muscles are ready to train each day.")
        }
        guard let g = i.recovery.suggestedGroup() else {
            return DailyAdvice(kind: .rest, title: "Let your muscles recover", detail: "Everything is still recovering. Light cardio is a good fit today.")
        }
        let ready = i.recovery.readyMuscles(g)
        let names = ready.map(\.shortName)
        return DailyAdvice(kind: .train, title: "Train \(g.name.lowercased()) today",
                           detail: "\(list(names)) \(names.count == 1 && !names[0].hasSuffix("s") ? "is" : "are") ready. "
                               + "Try \(list(ExerciseLibrary.ideas(for: ready), lowercaseFirst: true)).")
    }

    private static func walking(_ i: Input) -> DailyAdvice? {
        guard i.stepGoal > 0 else { return nil }
        let left = i.stepGoal - (i.steps ?? 0)
        guard left > 0 else {
            return DailyAdvice(kind: .stepsDone, title: "Step goal done", detail: "You passed \(grouped(i.stepGoal)) steps today.")
        }
        // About 100 steps a minute at a normal walking pace.
        let minutes = max(5, Int((left / 100 / 5).rounded(.up)) * 5)
        return DailyAdvice(kind: .walk, title: "Walk \(grouped(left)) more steps", detail: "That's about \(minutes) minutes of walking to reach \(grouped(i.stepGoal)).")
    }

    private static func bedtime(_ i: Input, calendar: Calendar, timeText: (Int) -> String) -> DailyAdvice? {
        guard let wake = usualWakeMinute(i.wakeTimes, calendar: calendar), i.sleepGoalMinutes > 0 else { return nil }
        let bed = ((wake - Int(i.sleepGoalMinutes)) % 1440 + 1440) % 1440
        let hours = i.sleepGoalMinutes / 60
        let h = hours == hours.rounded() ? "\(Int(hours))" : String(format: "%.1f", hours)
        return DailyAdvice(kind: .bedtime, title: "Be asleep by \(timeText(bed))",
                           detail: "That gives you \(h) hours before your usual \(timeText(wake)) wake-up.")
    }

    /// Median wake-up time in minutes after midnight, rounded to 5. Needs 3 nights.
    static func usualWakeMinute(_ times: [Date], calendar: Calendar) -> Int? {
        guard times.count >= 3 else { return nil }
        let mins = times.map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) }.sorted()
        return Int((Double(mins[mins.count / 2]) / 5).rounded()) * 5 % 1440
    }

    private static func grouped(_ v: Double) -> String { FormatToken.grouped(Int(v.rounded())) }

    private static func list(_ s: [String], lowercaseFirst: Bool = false) -> String {
        guard s.count > 1 else { return lowercaseFirst ? (s.first ?? "").lowercased() : s.first ?? "" }
        let lower = [lowercaseFirst ? s[0].lowercased() : s[0]] + s.dropFirst().map { $0.lowercased() }
        return lower.dropLast().joined(separator: ", ") + " and " + lower.last!
    }
}

/// Starting goals suggested during setup from the user's own last 30 days.
public enum GoalSuggestion {
    /// A little above the current average, so it's a stretch but reachable.
    public static func steps(average: Double?) -> Double {
        guard let a = average, a > 0 else { return 8000 }
        return min(15_000, max(4000, (a * 1.1 / 500).rounded() * 500))
    }
    public static func exerciseMinutes(average: Double?) -> Double {
        guard let a = average, a > 0 else { return 30 }
        return min(90, max(15, (a * 1.1 / 5).rounded() * 5))
    }
}
