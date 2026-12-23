import XCTest
@testable import PulseCore

final class TodayTests: XCTestCase {
    let today = DayKey(year: 2026, month: 12, day: 23)
    let cal = Calendar.pulse(TimeZone(identifier: "America/New_York")!)
    var now: Date { today.date(cal, hour: 12) }

    func rows(_ id: MetricID, _ values: [Int: Double]) -> [DailyAggregate] {
        values.map { ago, v in DailyAggregate(metric: id, day: today.addingDays(-ago), sum: v, average: v, count: 1) }
    }

    func testRecentVsBaselineSkipsTodayForTotals() throws {
        var v: [Int: Double] = [0: 10]            // partial day must not count
        for d in 1...7 { v[d] = 9000 }
        for d in 8...37 { v[d] = 6000 }
        v[38] = 90_000                            // older than 30 days before
        let c = try XCTUnwrap(Trends.recentVsBaseline(rows(.steps, v), metric: MetricRegistry.type(.steps)!, today: today))
        XCTAssertEqual(c.current, 9000)
        XCTAssertEqual(c.previous, 6000)
        XCTAssertEqual(c.previousDays, 30)
        XCTAssertEqual(c.direction(higherIsBetter: true), 1)
    }

    func testRecentVsBaselineWorksWithShortHistoryAndIncludesTodayForHeart() throws {
        let m = MetricRegistry.type(.restingHeartRate)!
        let c = try XCTUnwrap(Trends.recentVsBaseline(rows(.restingHeartRate, [0: 50, 1: 50, 2: 50, 8: 56, 9: 56, 10: 56]), metric: m, today: today))
        XCTAssertEqual(c.currentDays, 3)
        XCTAssertEqual(c.direction(higherIsBetter: m.higherIsBetter), 1, "a lower resting heart rate is an improvement")
        XCTAssertNil(Trends.recentVsBaseline(rows(.restingHeartRate, [0: 50, 1: 50, 8: 56]), metric: m, today: today))
    }

    func advice(readiness: Double? = 80, steps: Double? = 6800, workouts: [GymWorkout] = [], wakes: [Date] = []) -> [DailyAdvice] {
        DailyAdvice.make(.init(recovery: GymRecovery(workouts: workouts, now: now), readiness: readiness, steps: steps, stepGoal: 10_000,
                               sleepGoalMinutes: 480, wakeTimes: wakes), calendar: cal) { String(format: "%d:%02d", $0 / 60, $0 % 60) }
    }

    func testAdvice() {
        let legs = GymWorkout(date: now.addingTimeInterval(-100 * 3600), name: "Legs", exercises: [
            GymExercise(name: "Squat", muscles: [.quads, .glutes]), GymExercise(name: "Curl", muscles: [.hamstrings, .calves])])
        let wakes = [1, 2, 3].map { today.addingDays(-$0).date(cal).addingTimeInterval(6.75 * 3600) }
        let a = advice(workouts: [legs], wakes: wakes)
        XCTAssertEqual(a.map(\.kind), [.train, .walk, .bedtime])
        XCTAssertEqual(a[0].title, "Train legs today")
        XCTAssertEqual(a[0].detail, "Quads, hamstrings, glutes and calves are ready. Try squat, leg curl and hip thrust.")
        XCTAssertEqual(a[1].title, "Walk 3,200 more steps")
        XCTAssertTrue(a[1].detail.contains("35 minutes"))
        XCTAssertEqual(a[2].title, "Be asleep by 22:45")
        XCTAssertTrue(a[2].detail.contains("8 hours before your usual 6:45"))
    }

    func testAdviceWithLowReadinessOrNoData() {
        XCTAssertEqual(advice(readiness: 20)[0].kind, .rest)
        XCTAssertEqual(advice(readiness: nil, steps: nil).map(\.kind), [.logWorkout, .walk])
        XCTAssertEqual(advice(steps: 12_000)[1].kind, .stepsDone)
    }

    func testGoalSuggestions() {
        XCTAssertEqual(GoalSuggestion.steps(average: nil), 8000)
        XCTAssertEqual(GoalSuggestion.steps(average: 7900), 8500)
        XCTAssertEqual(GoalSuggestion.steps(average: 500), 4000)
        XCTAssertEqual(GoalSuggestion.exerciseMinutes(average: 38), 40)
    }
}
