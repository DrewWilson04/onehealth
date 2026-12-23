import XCTest
@testable import PulseCore

final class GymTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func workout(_ hoursAgo: Double, _ names: String...) -> GymWorkout {
        GymWorkout(date: now.addingTimeInterval(-hoursAgo * 3600), name: "W", exercises: names.map {
            GymExercise(name: $0, sets: 3, reps: 10, muscles: ExerciseLibrary.muscles(for: $0) ?? [])
        })
    }

    func testEveryMuscleBelongsToAGroupAndShouldersSplitInThree() {
        XCTAssertEqual(MuscleGroup.allCases.flatMap(\.muscles).count, Muscle.allCases.count)
        XCTAssertEqual(MuscleGroup.shoulders.muscles, [.frontDelts, .sideDelts, .rearDelts])
    }

    func testStatusWalksFromRedToGreen() {
        for (h, s) in [(1.0, RecoveryStatus.justTrained), (30, .recovering), (50, .soon), (73, .ready)] {
            XCTAssertEqual(GymRecovery(workouts: [workout(h, "Lateral raise")], now: now).status(.sideDelts), s, "\(h)h")
        }
        XCTAssertEqual(GymRecovery(workouts: [], now: now).status(.quads), .ready)
    }

    func testMostRecentWorkoutWinsAndFutureIsIgnored() {
        let r = GymRecovery(workouts: [workout(100, "Squat"), workout(2, "Squat"), workout(-5, "Bench press")], now: now)
        XCTAssertEqual(r.status(.quads), .justTrained)
        XCTAssertNil(r.lastHit(.midChest))
        XCTAssertEqual(r.readyDate(.quads), now.addingTimeInterval(70 * 3600))
    }

    func testGroupSummaryAndSuggestion() {
        let r = GymRecovery(workouts: [workout(120, "Squat", "Leg curl"), workout(28, "Calf raise"), workout(5, "Bench press")], now: now)
        XCTAssertEqual(r.summary(.legs).status, .ready)
        XCTAssertEqual(r.summary(.legs).label, "3 of 4 ready")
        XCTAssertEqual(r.suggestedGroup(), .legs)
        XCTAssertNil(GymRecovery(workouts: [], now: now).suggestedGroup())
    }

    func testExerciseMatching() {
        XCTAssertEqual(ExerciseLibrary.muscles(for: "Reverse fly"), [.rearDelts, .traps])
        XCTAssertEqual(ExerciseLibrary.muscles(for: "Leg curls 3x12"), [.hamstrings])
        XCTAssertEqual(ExerciseLibrary.muscles(for: "barbell curl"), [.biceps, .forearms])
        XCTAssertNil(ExerciseLibrary.muscles(for: "throw a ball"))
        XCTAssertNil(ExerciseLibrary.muscles(for: "chicken burrito"))
    }

    func testParsesAFullWorkout() {
        let q = QuickLogParser.parse("Bench 4x8 at 185, incline dumbbell 3x10 with 60s, then 20 min on the bike", imperial: true)
        XCTAssertEqual(q.exercises.map(\.name), ["Bench press", "Incline dumbbell press", "Bike"])
        XCTAssertEqual(q.exercises[0].sets, 4)
        XCTAssertEqual(q.exercises[0].reps, 8)
        XCTAssertEqual(q.exercises[0].weightKg!, 185 * 0.45359237, accuracy: 0.001)
        XCTAssertEqual(q.exercises[1].weightKg!, 60 * 0.45359237, accuracy: 0.001)
        XCTAssertTrue(q.exercises[1].muscles.contains(.upperChest))
        XCTAssertEqual(q.exercises[2].minutes, 20)
        XCTAssertTrue(q.unrecognized.isEmpty)
    }

    func testParsesUnitsAndSetsOf() {
        let q = QuickLogParser.parse("Squat 3 sets of 10 at 100 kg and rows 3x8", imperial: true)
        XCTAssertEqual(q.exercises.count, 2)
        XCTAssertEqual(q.exercises[0].weightKg, 100)
        XCTAssertNil(q.exercises[1].weightKg)
        XCTAssertNil(QuickLogParser.parse("Curl 3 sets of 10", imperial: true).exercises[0].weightKg)
        XCTAssertEqual(QuickLogParser.parse("Squat 5x5 at 100", imperial: false).exercises[0].weightKg, 100)
    }

    func testParsesRunWaterAndWeight() {
        let run = QuickLogParser.parse("Ran 5 km in 27 min", imperial: true).exercises[0]
        XCTAssertEqual(run.distanceMeters, 5000)
        XCTAssertEqual(run.minutes, 27)
        XCTAssertEqual(run.muscles, [.calves])
        XCTAssertEqual(QuickLogParser.parse("3 glasses of water", imperial: true).waterML, 720)
        XCTAssertEqual(QuickLogParser.parse("500 ml water", imperial: false).waterML, 500)
        XCTAssertEqual(QuickLogParser.parse("two liters of water", imperial: false).waterML, 2000)
        XCTAssertEqual(QuickLogParser.parse("Weighed 182 lb this morning", imperial: true).bodyWeightKg!, 82.55, accuracy: 0.01)
        XCTAssertNil(QuickLogParser.parse("weighed 5 lb", imperial: true).bodyWeightKg)
    }

    func testFoodIsNotGuessed() {
        let q = QuickLogParser.parse("Chicken burrito and a Coke", imperial: true)
        XCTAssertTrue(q.isEmpty)
        XCTAssertEqual(q.unrecognized, ["Chicken burrito and a Coke"])
        XCTAssertTrue(QuickLogParser.parse("", imperial: true).unrecognized.isEmpty)
    }

    func testConsistencyStreak() {
        let t = DayKey(year: 2026, month: 12, day: 23)
        let s = Consistency.compute(steps: [t.addingDays(-1): 9000, t.addingDays(-5): 9000], exerciseMinutes: [t.addingDays(-2): 31, t: 5],
                                    workoutDays: [t.addingDays(-3)], stepGoal: 8000, exerciseGoal: 30, today: t)
        XCTAssertEqual(s.current, 3, "today isn't over, so it doesn't break the streak")
        XCTAssertFalse(s.metCurrentPeriod)
        XCTAssertEqual(s.longest, 3)
        XCTAssertEqual(s.recent, [false, true, false, true, true, true, false])
    }
}
