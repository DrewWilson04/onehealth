import XCTest
@testable import PulseCore

final class NotificationPlanTests: XCTestCase {
    let wednesday = DayKey(year: 2026, month: 12, day: 23)
    let saturday = DayKey(year: 2026, month: 12, day: 26)
    let numbers = SummaryNumbers(steps: 8240, exerciseMinutes: 34, workoutDays: 1, goalDays: 1, streak: 6)

    func plan(_ level: NotificationLevel, _ day: DayKey? = nil, now: Int = 0, morning: Int = 450, evening: Int = 1230, seed: UInt64 = 42,
              numbers: SummaryNumbers? = nil, week: SummaryNumbers? = nil) -> [PlannedNotification] {
        NotificationPlan.make(level: level, today: day ?? wednesday, nowMinute: now, morning: morning, evening: evening, name: "Alex", seed: seed,
                              day: numbers, week: week)
    }

    func testHowManyEachLevelSends() {
        XCTAssertTrue(plan(.off).isEmpty)
        XCTAssertEqual(plan(.few).filter { $0.day == wednesday }.map(\.kind), [.morning, .evening])
        XCTAssertEqual(plan(.lots).filter { $0.day == wednesday }.map(\.kind), [.morning, .nudge, .nudge, .nudge, .nudge, .evening])
        XCTAssertLessThanOrEqual(plan(.lots).count, 64, "iOS drops anything past 64")
        XCTAssertEqual(Set(plan(.lots).map(\.id)).count, plan(.lots).count)
    }

    func testNudgesStayInTheDayAndApart() {
        for seed in 0..<300 as Range<UInt64> {
            for (m, e) in [(450, 1230), (690, 1020), (240, 1380)] {
                let p = plan(.lots, morning: m, evening: e, seed: seed)
                for (_, day) in Dictionary(grouping: p, by: \.day) {
                    let times = day.map(\.minute)
                    XCTAssertEqual(times, times.sorted())
                    for (a, b) in zip(times, times.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 20) }
                    XCTAssertEqual(times.first, m)
                    XCTAssertEqual(times.last, e)
                }
            }
        }
    }

    func testReplanningChangesNothingAlreadyPlanned() {
        let early = plan(.lots, now: 0), later = plan(.lots, now: 800)
        XCTAssertEqual(later, early.filter { $0.day != wednesday || $0.minute > 800 })
        XCTAssertNotEqual(plan(.lots, seed: 1).map(\.minute), plan(.lots, seed: 2).map(\.minute), "different phones differ")
    }

    func testSummaryUsesNumbersOnlyWhenTheyreFresh() {
        func evening(_ now: Int) -> PlannedNotification { plan(.few, now: now, numbers: numbers).first { $0.kind == .evening }! }
        XCTAssertEqual(evening(1200).body, "8,240 steps, 34 exercise minutes, workout done. That's 6 days in a row.")
        XCTAssertFalse(evening(600).body.contains("8,240"), "morning numbers would be wrong by evening")
        let tomorrow = plan(.few, now: 1200, numbers: numbers).last { $0.kind == .evening }!
        XCTAssertFalse(tomorrow.body.contains("8,240"))
        XCTAssertEqual(NotificationPlan.daySummary(SummaryNumbers()).title, "Your day in review", "no data, no zeros")
        XCTAssertEqual(NotificationPlan.daySummary(SummaryNumbers(steps: 2100)).body, "2,100 steps. Tomorrow is a fresh start.")
        XCTAssertEqual(NotificationPlan.daySummary(SummaryNumbers(workoutDays: 1, goalDays: 1, streak: 1)).body, "Workout done. You hit your goal.")
    }

    func testSaturdaySumsUpTheWeek() {
        let week = SummaryNumbers(steps: 52_310, exerciseMinutes: 210, sleepMinutes: 432, workoutDays: 3, goalDays: 5, streak: 2)
        let e = plan(.few, saturday, now: 1200, numbers: numbers, week: week).first { $0.kind == .evening }!
        XCTAssertEqual(e.title, "Your week in review")
        XCTAssertEqual(e.body, "52,310 steps, 210 exercise minutes, 3 workout days, 7h 12m average sleep. You hit your goal on 5 of 7 days.")
        XCTAssertEqual(plan(.few).filter { $0.title == "Your week in review" }.map(\.day), [saturday], "once a week")
        XCTAssertEqual(NotificationPlan.weekStart(saturday), DayKey(year: 2026, month: 12, day: 20))
        XCTAssertEqual(NotificationPlan.weekStart(DayKey(year: 2026, month: 12, day: 20)), DayKey(year: 2026, month: 12, day: 20))
    }

    func testMessagesDontRepeatBackToBack() {
        for seed in 0..<40 as Range<UInt64> {
            let list = Array(0..<23)
            let seen = (0..<230).map { NotificationPlan.pick(list, $0 + 2_461_000, seed) }
            for (a, b) in zip(seen, seen.dropFirst()) { XCTAssertNotEqual(a, b) }
            let start = 23 - 2_461_000 % 23
            XCTAssertEqual(Set(seen[start..<start + 23]).count, 23, "every message once per round")
        }
    }

    func testMessagesFitAndAvoidTouchySubjects() {
        let all = NotificationMessages.morning + NotificationMessages.nudges.map { $0.title + " " + $0.body }
        XCTAssertEqual(Set(all).count, all.count)
        for m in all {
            XCTAssertLessThan(m.count, 110, m)
            for word in ["weight", "calorie", "skinny", " fat", "lazy", "shame", "burn off"] { XCTAssertFalse(m.lowercased().contains(word), m) }
        }
    }
}
