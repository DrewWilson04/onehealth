import XCTest
@testable import PulseCore

final class LiveReadinessTests: XCTestCase {
    let cal = Calendar.pulse(TimeZone(identifier: "UTC")!)
    let day = DayKey(year: 2026, month: 12, day: 23)
    var start: Date { day.start(in: cal) }
    let profile = HRProfile(maxHR: 190, restingHR: 55)

    func at(_ hour: Double) -> Date { start.addingTimeInterval(hour * 3600) }
    /// A calm day at 68 bpm from 7:00, with an optional hour of exercise.
    func live(_ hour: Double, bpm: Double? = nil, from: Double = 16, sessions: [EffortSession] = [], food: [FoodIntake] = [], naps: [DateInterval] = [],
              wake: Double? = 7, load: Double = 60) -> ScoreResult {
        let hr = stride(from: 7.0, to: hour, by: 1.0 / 60).map { h in HRPoint(time: at(h), bpm: bpm != nil && h >= from && h < from + 1 ? bpm! : 68) }
        let history = Dictionary(uniqueKeysWithValues: (1...28).map { (day.addingDays(-$0), load) })
        return LiveReadiness.apply(to: ScoreResult(kind: .readiness, day: day, value: 80), dayStart: start, wake: wake.map(at), now: at(hour), hr: hr,
                                   sessions: sessions, food: food, weightKg: 80, naps: naps, loadHistory: history, profile: profile)
    }

    func testStartsAtMorningAndFallsSmoothly() {
        XCTAssertEqual(live(7).value!, 80, accuracy: 0.01)
        let day = stride(from: 7.0, through: 23, by: 0.25).map { live($0).value! }
        for (a, b) in zip(day, day.dropFirst()) {
            XCTAssertLessThanOrEqual(b, a)
            XCTAssertLessThan(a - b, 1, "no jumps at any time of day")
        }
        XCTAssertEqual(day.last!, 80 * (1 - 0.25 * (1 - exp(-16 / 18.2))), accuracy: 0.06)
    }

    func testDependsOnTimeAwakeNotTheClock() {
        let early = LiveReadiness.pressure(wake: at(5), now: at(13), naps: [])
        XCTAssertEqual(early, LiveReadiness.pressure(wake: at(11), now: at(19), naps: []), accuracy: 1e-9)
    }

    func testTrainingDropsItAndThenFades() {
        let after = live(17, bpm: 150)
        XCTAssertLessThan(after.value!, live(17).value! - 8)
        XCTAssertLessThan(live(17, bpm: 165).value!, after.value!, "harder costs more")
        XCTAssertGreaterThan(after.extras["training"]!, live(23, bpm: 150).extras["training"]!)
        XCTAssertLessThan(live(17, bpm: 150, load: 40).value!, live(17, bpm: 150, load: 150).value!, "the same workout costs a fitter person less")
    }

    func testRecoveryTimesMatchTheStudies() {
        XCTAssertEqual(exp(-24 / LiveReadiness.tau(hardness: 0)), 0.05, accuracy: 0.001)
        XCTAssertEqual(exp(-48 / LiveReadiness.tau(hardness: 1)), 0.05, accuracy: 0.001)
    }

    func testFoodHelpsOnlyAfterTraining() {
        let meal = FoodIntake(time: at(17.5), carbs: 96, protein: 30)
        let fed = live(19, bpm: 150, food: [meal]), hungry = live(19, bpm: 150)
        XCTAssertGreaterThan(fed.value!, hungry.value!)
        XCTAssertGreaterThan(fed.extras["refuel"]!, 0)
        XCTAssertEqual(live(19, food: [meal]).value!, live(19).value!, "nothing to refuel on a calm day")
        let before = live(19, bpm: 150, food: [FoodIntake(time: at(9), carbs: 96, protein: 30)])
        XCTAssertEqual(before.value!, hungry.value!)
    }

    func testRatedLiftingCountsWithoutDoubleCounting() {
        let lift = EffortSession(start: at(16), end: at(17), effort: 7)
        XCTAssertLessThan(live(17, sessions: [lift]).value!, live(17).value! - 8, "heart rate barely rose")
        // Heart rate already explains more than the rating: nothing is added.
        XCTAssertEqual(live(17, bpm: 170, sessions: [EffortSession(start: at(16), end: at(17), effort: 3)]).value!, live(17, bpm: 170).value!)
        // An unrated walk with heart rate goes by heart rate alone.
        XCTAssertEqual(live(17, sessions: [EffortSession(start: at(16), end: at(17), effort: 3, isGuess: true)]).value!, live(17).value!)
    }

    func testNapRestoresAndMissingNightStillCountsTraining() {
        XCTAssertGreaterThan(live(18, naps: [DateInterval(start: at(14), end: at(15.5))]).value!, live(18).value!)
        XCTAssertEqual(live(20, wake: nil).value!, 80)
        XCTAssertLessThan(live(20, bpm: 150, wake: nil).value!, 80)
        XCTAssertTrue(live(20, wake: nil).missingInputs.contains("Time you woke up"))
    }

    func testStaysInRangeOnAnExtremeDay() {
        let v = live(23, sessions: [EffortSession(start: at(8), end: at(22), effort: 10)]).value!
        XCTAssertGreaterThan(v, 0)
        XCTAssertLessThan(v, 45)
    }

    func testWeeklyHRVSoftensOneBadNight() {
        func hrv(_ week: Double) -> [DayKey: Double] {
            var h = Dictionary(uniqueKeysWithValues: (1...30).map { (day.addingDays(-$0), $0 < 7 ? week : 50 + ($0 % 2 == 0 ? 3.0 : -3)) })
            h[day] = 42
            return h
        }
        let steady = ReadinessScorer.score(day: day, .init(hrv: hrv(50), rhr: [:], sleep: nil)).value!
        let slump = ReadinessScorer.score(day: day, .init(hrv: hrv(43), rhr: [:], sleep: nil)).value!
        XCTAssertGreaterThan(steady, ReadinessScorer.hrvScore(z: (log(42) - log(50)) / 0.1))
        XCTAssertGreaterThan(steady, slump)
    }
}
