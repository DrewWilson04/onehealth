import XCTest
@testable import PulseCore

final class GymSessionTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func log(_ texts: String..., start: Double = 0) -> GymWorkout {
        var w = GymWorkout.live(from: at(start))
        for (i, t) in texts.enumerated() {
            let q = QuickLogParser.parse(t, imperial: true, continuing: w.lastExercise)
            XCTAssertEqual(q.unrecognized, [], t)
            w.add(q.exercises, at: at(start + Double(i + 1) * 5))
        }
        return w
    }
    func rows(_ w: GymWorkout) -> [String] {
        w.exercises.map { "\($0.name) \($0.sets)x\($0.reps ?? 0)@\(Int((($0.weightKg ?? 0) / 0.45359237).rounded()))" }
    }
    func garmin(_ start: Double, _ minutes: Double, id: String = "G") -> GymWorkout {
        var w = GymWorkout(date: at(start), name: "Strength Training", durationMinutes: minutes,
                           exercises: [GymExercise(name: "Strength Training", minutes: minutes, muscles: [])], healthKitID: id,
                           activityType: "traditionalStrengthTraining")
        w.recordedElsewhere = true
        w.energyKcal = 310
        w.averageHeartRate = 121
        w.sourceName = "Garmin Connect"
        return w
    }

    func testSetsJoinTheirMovement() {
        let w = log("bench 185x8", "bench 185x8", "lat pulldown 140x10", "bench 205x5")
        XCTAssertEqual(rows(w), ["Bench press 2x8@185", "Bench press 1x5@205", "Lat pulldown 1x10@140"])
    }

    func testBareSetsCarryOnFromTheLastOne() {
        let w = log("lat pulldown 140x10", "bench 185x8", "185x8", "same again", "another set", "205x5", "6 reps")
        XCTAssertEqual(rows(w), ["Lat pulldown 1x10@140", "Bench press 4x8@185", "Bench press 1x5@205", "Bench press 1x6@205"])
        // Going back to an earlier movement makes that the one to carry on from.
        let back = log("bench 185x8", "squat 225x5", "bench 185x8", "185x6")
        XCTAssertEqual(rows(back), ["Bench press 2x8@185", "Bench press 1x6@185", "Squat 1x5@225"])
    }

    func testBareSetsNeedAWorkoutToCarryOnFrom() {
        XCTAssertEqual(QuickLogParser.parse("185x8", imperial: true).unrecognized, ["185x8"])
        let food = QuickLogParser.parse("Fairlife shake 30g", imperial: true, continuing: log("bench 185x8").lastExercise)
        XCTAssertEqual(food.exercises, [])
    }

    func testDifferentEquipmentIsADifferentMovement() {
        var w = GymWorkout.live(from: t0)
        w.add([GymExercise(name: "Bench press", reps: 8, weightKg: 80, muscles: [.midChest])], at: at(1))
        let db = GymExercise(name: "Bench press", reps: 8, weightKg: 30, equipment: .dumbbell, muscles: [.midChest])
        XCTAssertNil(w.movementIndex(for: db))
        w.add([db], at: at(2))
        w.add([GymExercise(name: "Bench press", reps: 8, weightKg: 30, equipment: .dumbbell, muscles: [.midChest])], at: at(3))
        XCTAssertEqual(w.exercises.map(\.sets), [1, 2])
    }

    func testFinishLeavesOutALongGap() {
        var w = log("bench 185x8", "185x8")
        w.finish(at: at(14))
        XCTAssertEqual(w.durationMinutes, 14)
        XCTAssertFalse(w.isLive)
        XCTAssertEqual(w.awaitsRecording, true)
        var late = log("bench 185x8", "185x8")
        late.finish(at: at(300))
        XCTAssertEqual(late.durationMinutes, 13)
    }

    func testFindsTheRecordingTheSetsWereDoneIn() {
        var w = log("bench 185x8", "185x8", "185x8")
        w.finish(at: at(16))
        XCTAssertEqual(w.recording(in: [garmin(-300, 40, id: "earlier"), garmin(-8, 60)])?.healthKitID, "G")
        XCTAssertEqual(w.recording(in: [garmin(4, 9)])?.healthKitID, "G", "started late, stopped early")
        XCTAssertNil(w.recording(in: [garmin(60, 40)]))
        var detailed = garmin(0, 30)
        detailed.exercises = [GymExercise(name: "Squat", sets: 5, reps: 5, muscles: [.quads])]
        XCTAssertNil(w.recording(in: [detailed]), "already has sets, so the user decides")
        XCTAssertNil(w.recording(in: [w]))
    }

    func testMergeKeepsSetsAndTakesTheRecordingsNumbers() throws {
        var w = log("bench 185x8", "185x8")
        w.name = "Chest day"
        w.rating = 8
        w.finish(at: at(12))
        let g = garmin(-5, 55)
        for (m, id) in [(w.merged(with: g), w.id), (g.merged(with: w), g.id)] {
            XCTAssertEqual(m.id, id)
            XCTAssertEqual(rows(m), ["Bench press 2x8@185"])
            XCTAssertEqual(m.name, "Chest day")
            XCTAssertEqual(m.date, at(-5))
            XCTAssertEqual(m.durationMinutes, 55)
            XCTAssertEqual(m.energyKcal, 310)
            XCTAssertEqual(m.averageHeartRate, 121)
            XCTAssertEqual(m.rating, 8)
            XCTAssertEqual(m.allHealthIDs, ["G"])
            XCTAssertNil(m.awaitsRecording)
            XCTAssertEqual(Set(m.mergedFrom ?? []), [w, g])
            XCTAssertEqual(try JSONDecoder().decode(GymWorkout.self, from: JSONEncoder().encode(m)), m)
        }
    }

    func testRecordingArrivingHoursLaterStillMatchesASavedWorkout() throws {
        var w = log("bench 185x8", "185x8")
        w.finish(at: at(12))
        w.healthKitID = "MINE"
        let late = try XCTUnwrap(w.recording(in: [garmin(-5, 55)]))
        let m = w.merged(with: late)
        XCTAssertEqual(m.healthKitID, "G")
        XCTAssertEqual(rows(m), ["Bench press 2x8@185"])
        XCTAssertNil(m.awaitsRecording)
    }

    func testMergedIDsSurviveAnAppleHealthRefresh() {
        var w = log("bench 185x8")
        w.finish(at: at(6))
        w.healthKitID = "MINE"
        var m = w.merged(with: garmin(30, 40))
        m.takeStats(from: garmin(30, 40))
        XCTAssertEqual(m.allHealthIDs, ["G", "MINE"])
        // Until our copy is gone, Apple Health's version carries our sets and looks like ours.
        var both = garmin(30, 40)
        both.recordedElsewhere = false
        m.takeStats(from: both)
        XCTAssertEqual(m.recordedElsewhere, true)
    }

    func testMergingTwoHandLoggedWorkoutsAddsTheirTime() {
        var a = log("bench 185x8"), b = log("squat 225x5", start: 60)
        a.finish(at: at(10))
        b.finish(at: at(80))
        XCTAssertTrue(a.canMerge(with: b))
        let m = b.merged(with: a)
        XCTAssertEqual(m.date, t0)
        XCTAssertEqual(m.durationMinutes, 30)
        XCTAssertEqual(m.setCount, 2)
        XCTAssertFalse(garmin(0, 10).canMerge(with: garmin(20, 10, id: "H")))
    }

    func testAddingSetsToARecordingReplacesItsPlaceholder() {
        var g = garmin(0, 50)
        g.add([GymExercise(name: "Squat", reps: 5, muscles: [.quads])], at: at(20))
        XCTAssertEqual(g.exercises.map(\.name), ["Squat"])
    }
}
