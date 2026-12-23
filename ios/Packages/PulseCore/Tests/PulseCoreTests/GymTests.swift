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
        // 3 main sets recover in about 48 h, so thirds are 16 h each.
        for (h, s) in [(1.0, RecoveryStatus.justTrained), (20, .recovering), (40, .soon), (49, .ready)] {
            XCTAssertEqual(GymRecovery(workouts: [workout(h, "Lateral raise")], now: now).status(.sideDelts), s, "\(h)h")
        }
        XCTAssertEqual(GymRecovery(workouts: [], now: now).status(.quads), .ready)
    }

    func testMostRecentWorkoutWinsAndFutureIsIgnored() {
        let r = GymRecovery(workouts: [workout(100, "Squat"), workout(2, "Squat"), workout(-5, "Bench press")], now: now)
        XCTAssertEqual(r.status(.quads), .justTrained)
        XCTAssertNil(r.lastHit(.midChest))
        XCTAssertEqual(r.readyDate(.quads), now.addingTimeInterval(46 * 3600))
    }

    func testGroupSummaryAndSuggestion() {
        let r = GymRecovery(workouts: [workout(120, "Squat", "Leg curl"), workout(28, "Calf raise"), workout(5, "Bench press")], now: now)
        XCTAssertEqual(r.summary(.legs).status, .ready)
        XCTAssertEqual(r.summary(.legs).label, "3 of 4 ready")
        XCTAssertEqual(r.suggestedGroup(), .legs)
        XCTAssertEqual(r.readyGroups(), [.legs, .back, .core], "never-trained groups follow the ones trained longest ago")
        XCTAssertEqual(r.nextReady()?.group, .shoulders)
        XCTAssertNil(GymRecovery(workouts: [], now: now).suggestedGroup())
        XCTAssertEqual(GymRecovery(workouts: [], now: now).readyGroups(), [])
    }

    func testRecoveryTimeGrowsWithSetsAndEffort() {
        func hours(_ sets: Int, _ rating: Int?, _ m: Muscle = .midChest) -> Double {
            let e = GymExercise(name: "Bench press", sets: sets, reps: 10, muscles: [.midChest, .triceps])
            return RecoveryModel.hours(for: m, in: GymWorkout(date: now, name: "W", exercises: [e], rating: rating))
        }
        XCTAssertEqual(hours(3, nil), 48)
        XCTAssertEqual(hours(9, nil), 72)
        XCTAssertEqual(hours(30, nil), 84)
        XCTAssertEqual(hours(3, nil, .triceps), 42, "helper muscles get half the sets")
        XCTAssertEqual(hours(3, 2), 36)
        XCTAssertEqual(hours(3, 9), 60)
        XCTAssertEqual(hours(3, 11), 72)
        XCTAssertEqual(hours(30, 11), 96, "capped")
        let run = GymWorkout(date: now, name: "Run", exercises: [GymExercise(name: "Run", minutes: 30, muscles: [.calves])])
        XCTAssertEqual(RecoveryModel.hours(for: .calves, in: run), 24)
    }

    func testAHardDayOutlastsALightOneAfterIt() {
        var hard = workout(40, "Squat")
        hard.exercises[0].sets = 10
        hard.rating = 11
        let r = GymRecovery(workouts: [hard, workout(29, "Squat")], now: now)
        XCTAssertEqual(r.recoveryHours(.quads), 96)
        XCTAssertEqual(r.readyDate(.quads), hard.date.addingTimeInterval(96 * 3600))
        XCTAssertEqual(r.status(.quads), .recovering)
    }

    func testLiftingARedMuscleAgainTurnsItPurple() {
        func status(_ m: Muscle, _ ws: GymWorkout...) -> RecoveryStatus { GymRecovery(workouts: ws, now: now).status(m) }
        // 3 sets are red for 16 h.
        XCTAssertEqual(status(.sideDelts, workout(12, "Lateral raise"), workout(1, "Lateral raise")), .overworked)
        XCTAssertEqual(status(.sideDelts, workout(1, "Lateral raise"), workout(12, "Lateral raise")), .overworked, "any order")
        XCTAssertEqual(status(.sideDelts, workout(20, "Lateral raise"), workout(1, "Lateral raise")), .justTrained, "it was orange by then")
        XCTAssertEqual(status(.sideDelts, workout(3, "Lateral raise"), workout(1, "Lateral raise")), .justTrained, "one gym visit, logged in two parts")
        XCTAssertEqual(status(.sideDelts, workout(30, "Lateral raise"), workout(20, "Lateral raise")), .recovering, "purple ends when red would")
        XCTAssertEqual(status(.sideDelts, workout(12, "Bench press"), workout(1, "Leg curl")), .ready, "different muscles")
        XCTAssertEqual(status(.sideDelts, workout(100, "Lateral raise"), workout(90, "Lateral raise"), workout(1, "Lateral raise")), .justTrained,
                       "an old double doesn't count against a fresh workout")
    }

    func testCardioDoesNotTurnAMusclePurple() {
        func walk(_ hoursAgo: Double) -> GymWorkout {
            GymWorkout(date: now.addingTimeInterval(-hoursAgo * 3600), name: "Walk", exercises: [GymExercise(name: "Walk", minutes: 30, muscles: [.quads, .calves])])
        }
        XCTAssertEqual(GymRecovery(workouts: [walk(6), walk(1)], now: now).status(.calves), .justTrained)
        XCTAssertEqual(GymRecovery(workouts: [workout(8, "Squat"), walk(1)], now: now).status(.quads), .justTrained)
    }

    func testOverworkedPartsShowInTheirGroupAndAreNotSuggested() {
        let r = GymRecovery(workouts: [workout(12, "Calf raise"), workout(1, "Calf raise")], now: now)
        XCTAssertEqual(r.summary(.legs).status, .overworked)
        XCTAssertEqual(r.summary(.legs).label, "1 of 4 overworked")
        XCTAssertFalse(r.readyGroups().contains(.legs))
    }

    func testFocusAndTotals() {
        let w = GymWorkout(date: now, name: "Push", exercises: [
            GymExercise(name: "Bench press", sets: 4, reps: 8, weightKg: 100, muscles: [.midChest, .frontDelts, .triceps]),
            GymExercise(name: "Pushdown", sets: 2, reps: 10, weightKg: 20, muscles: [.triceps]),
            GymExercise(name: "Bike", minutes: 20, muscles: [.quads])])
        XCTAssertEqual(w.sets(for: .triceps), 4)
        XCTAssertEqual(w.focus(.midChest), 1)
        XCTAssertEqual(w.focus(.frontDelts), 0.5)
        XCTAssertEqual(w.focus(.quads), 0.25)
        XCTAssertEqual(w.focus(.abs), 0)
        XCTAssertEqual(w.volumeKg, 3600)
        XCTAssertEqual(w.setCount, 6)
    }

    func healthWorkout(bundle: String, metadata: [String: String]) -> Sample {
        Sample(id: "3F2504E0-4F89-41D3-9A0C-0305E82C3301", type: .workout, value: 52, unit: .minute, start: now, end: now.addingTimeInterval(52 * 60),
               source: SourceRef(bundleId: bundle, name: "Garmin Connect"), metadata: metadata)
    }

    func testAppleHealthWorkoutAsksForDetailsUntilTheyAreAdded() throws {
        let s = healthWorkout(bundle: "com.garmin.connect.mobile", metadata: [
            WorkoutInfo.activityTypeKey: "traditionalStrengthTraining", WorkoutInfo.energyKey: "310", WorkoutInfo.avgHRKey: "121",
            WorkoutInfo.mergedFromKey: "A,B"])
        let w = try XCTUnwrap(GymWorkout(sample: s, name: "Strength Training", ownBundle: "com.test.app"))
        XCTAssertEqual(w, GymWorkout(sample: s, name: "Strength Training", ownBundle: "com.test.app"), "ids are stable between reads")
        XCTAssertTrue(w.needsDetails)
        XCTAssertEqual(w.sourceName, "Garmin Connect")
        XCTAssertEqual(w.energyKcal, 310)
        XCTAssertEqual(w.allHealthIDs, [s.id, "A", "B"])

        var rated = w
        rated.rating = 7
        XCTAssertFalse(rated.needsDetails)
        var detailed = w
        detailed.exercises = [GymExercise(name: "Squat", sets: 5, reps: 5, muscles: [.quads])]
        XCTAssertFalse(detailed.needsDetails)

        let ours = try XCTUnwrap(GymWorkout(sample: healthWorkout(bundle: "com.test.app", metadata: [:]), name: "Run", ownBundle: "com.test.app"))
        XCTAssertFalse(ours.needsDetails)
    }

    func testDetailsAddedByHandKeepAppleHealthStats() throws {
        let s = healthWorkout(bundle: "com.garmin", metadata: [WorkoutInfo.energyKey: "310", WorkoutInfo.mergedFromKey: "MINE"])
        let h = try XCTUnwrap(GymWorkout(sample: s, name: "Strength Training", ownBundle: "x"))
        var mine = GymWorkout(date: now, name: "Push day", exercises: [], healthKitID: "MINE")
        mine.takeStats(from: h)
        XCTAssertEqual(mine.energyKcal, 310)
        XCTAssertEqual(mine.name, "Push day")
        XCTAssertEqual(Set(mine.allHealthIDs), ["MINE", s.id])
    }

    func testWorkoutsSavedByEarlierVersionsStillLoad() throws {
        let old = #"[{"id":"3F2504E0-4F89-41D3-9A0C-0305E82C3301","date":0,"name":"Push day","exercises":[],"isSample":false}]"#
        let w = try JSONDecoder().decode([GymWorkout].self, from: Data(old.utf8))
        XCTAssertEqual(w.first?.name, "Push day")
        XCTAssertNil(w.first?.rating)
    }

    func testMergingKeepsSetsTypedInTheApp() {
        let a = healthWorkout(bundle: "com.apple.health.x", metadata: [:])
        var b = healthWorkout(bundle: "com.test.app", metadata: [WorkoutInfo.setsKey: "[]"])
        b.id = "B"
        XCTAssertNotNil(WorkoutMerger.merge([a, b], priority: .default).first?.metadata?[WorkoutInfo.setsKey])
    }

    func testEveryIdeaIsAnExerciseWeRecognize() {
        for m in Muscle.allCases {
            let idea = ExerciseLibrary.ideas(for: [m])[0]
            XCTAssertEqual(ExerciseLibrary.muscles(for: idea)?.first, m, idea)
        }
    }

    func testAppChallenges() {
        let day = DayKey(year: 2026, month: 12, day: 23)          // a Wednesday
        let week = AppChallenges.weekly(day)
        XCTAssertEqual(week.count, 3)
        XCTAssertEqual(week[0].start, DayKey(year: 2026, month: 12, day: 21))
        XCTAssertEqual(week[0].end, DayKey(year: 2026, month: 12, day: 27))
        XCTAssertEqual(week.map(\.id), AppChallenges.weekly(day.addingDays(4)).map(\.id))
        XCTAssertNotEqual(week.map(\.id), AppChallenges.weekly(day.addingDays(7)).map(\.id))
        let month = AppChallenges.monthly(day)
        XCTAssertEqual(month.start, DayKey(year: 2026, month: 12, day: 1))
        XCTAssertEqual(month.end, DayKey(year: 2026, month: 12, day: 31))

        var c = week[0]
        var i = AppChallenge.Inputs()
        i.steps = [day: 12_000, day.addingDays(-1): 9000, day.addingDays(-9): 20_000]
        i.workouts = [day: 2]
        i.muscleGroups = [day: [.legs, .core], day.addingDays(-1): [.legs]]
        c.measure = .stepDays(10_000)
        XCTAssertEqual(c.value(i), 1)
        c.measure = .steps
        XCTAssertEqual(c.value(i), 21_000, "days outside the challenge don't count")
        c.measure = .muscleGroups
        XCTAssertEqual(c.value(i), 2)
        c.measure = .workouts
        c.target = 2
        XCTAssertTrue(c.isDone(i))
    }

    func testExerciseMatching() {
        XCTAssertEqual(ExerciseLibrary.muscles(for: "Reverse fly"), [.rearDelts, .traps])
        XCTAssertEqual(ExerciseLibrary.muscles(for: "Leg curls 3x12"), [.hamstrings])
        XCTAssertEqual(ExerciseLibrary.muscles(for: "barbell curl"), [.biceps, .forearms])
        XCTAssertEqual(ExerciseLibrary.muscles(for: "Crunches 3x20"), [.abs])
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
        XCTAssertEqual(run.muscles, [.quads, .calves, .hamstrings, .glutes])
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
