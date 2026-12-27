import XCTest
@testable import PulseCore

final class WorkoutSplitTests: XCTestCase {
    func testReadyMadeSplitsUseKnownExercises() {
        let all = WorkoutSplit.readyMade
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        let days = all.flatMap(\.days)
        XCTAssertEqual(Set(days.map(\.id)).count, days.count)
        for e in days.flatMap(\.exercises) {
            XCTAssertEqual(ExerciseLibrary.find(e.name)?.name, e.name)
            XCTAssertFalse(e.muscles.isEmpty, e.name)
            XCTAssertTrue(e.holdSeconds != nil || (e.reps ?? 0) > 0, e.name)
        }
    }

    func testReadingTypedExercises() {
        let r = WorkoutSplit.exercises(from: "bench 4x8, squats, plank, Zercher thing", imperial: true)
        XCTAssertEqual(r.found.map(\.name), ["Bench press", "Squat", "Plank", "Zercher thing"])
        XCTAssertEqual(r.found.map(\.sets), [4, 3, 3, 3])
        XCTAssertEqual(r.found.map(\.reps), [8, 10, nil, 10])
        XCTAssertTrue(r.unread.isEmpty)
        for text in ["Run", "run", "20 min on the bike"] {
            let c = WorkoutSplit.exercises(from: text, imperial: true).found
            XCTAssertEqual(c.map(\.isCardio), [true], text)
            XCTAssertEqual(c.first?.minutes, 20, text)
        }
    }

    func testCleaning() {
        XCTAssertNil(WorkoutSplit(name: "x", days: [.init(name: "A")]).cleaned())
        let s = WorkoutSplit(name: " ", days: [.init(name: "A"), .init(name: " ", exercises: [GymExercise(name: "Squat", muscles: [.quads])])]).cleaned()
        XCTAssertEqual(s?.name, "My split")
        XCTAssertEqual(s?.days.map(\.name), ["Day 2"])
    }

    func testFollowingADay() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day = WorkoutSplit.readyMade[0].days[0], bench = day.exercises[0]
        var w = GymWorkout.live(from: now, following: day)
        XCTAssertEqual(w.name, "Push")
        var before = bench
        before.weightKg = 80
        let first = w.nextSet(of: bench, lastTime: before)
        XCTAssertEqual(first.weightKg, 80)
        XCTAssertEqual(first.sets, 1)
        w.add([first], at: now)
        w.add([GymExercise(name: "Bench press", reps: 6, weightKg: 85, muscles: bench.muscles)], at: now)
        XCTAssertEqual(w.setsDone(bench), 2)
        XCTAssertEqual(w.nextSet(of: bench, lastTime: before).weightKg, 85)
        let saved = try JSONDecoder().decode(GymWorkout.self, from: JSONEncoder().encode(w))
        XCTAssertEqual(saved.plan, day.exercises)
        w.finish(at: now.addingTimeInterval(3600))
        XCTAssertNil(w.plan)
    }

    func testEffortForReadiness() {
        var w = GymWorkout(date: Date(), name: "Push", durationMinutes: 60, exercises: [GymExercise(name: "Squat", sets: 3, reps: 5, muscles: [.quads])])
        XCTAssertEqual(w.effortSession?.effort, 5)
        XCTAssertEqual(w.effortSession?.isGuess, false)
        w.rating = 11
        XCTAssertEqual(w.effortSession!.effort, 10, accuracy: 0.001)
        w.isSample = true
        XCTAssertNil(w.effortSession)
        let walk = GymWorkout(date: Date(), name: "Walk", durationMinutes: 40, exercises: [GymExercise(name: "Walk", minutes: 40, muscles: [])])
        XCTAssertEqual(walk.effortSession?.isGuess, true)
    }
}
