import Foundation

/// The "days of consistency" streak shown at the top of Today and on the
/// profile. A day counts when the user hits their step goal OR their exercise
/// goal OR records a workout, so a rest day with a walk keeps it alive. Today
/// never breaks the streak until it is over.
public enum Consistency {
    public static func compute(steps: [DayKey: Double], exerciseMinutes: [DayKey: Double], workoutDays: Set<DayKey>,
                               stepGoal: Double, exerciseGoal: Double, today: DayKey) -> StreakInfo {
        var daily: [DayKey: Double] = [:]
        for (d, v) in steps where v >= stepGoal { daily[d] = 1 }
        for (d, v) in exerciseMinutes where v >= exerciseGoal { daily[d] = 1 }
        for d in workoutDays { daily[d] = 1 }
        return Streaks.compute(goal: Goal(id: "consistency", metric: .steps, target: 1),
                               metric: MetricRegistry.type(.steps)!, daily: daily, today: today)
    }
}
