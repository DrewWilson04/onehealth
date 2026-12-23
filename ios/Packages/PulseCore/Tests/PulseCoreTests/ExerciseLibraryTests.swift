import XCTest
@testable import PulseCore

final class ExerciseLibraryTests: XCTestCase {
    /// Our main muscle against an independent list of 741 exercises. The rest
    /// are mostly rare drills we don't know, which the app says plainly.
    func testAgreesWithAnIndependentDatabase() throws {
        struct File: Decodable { var exercises: [[Either]] }
        enum Either: Decodable {
            case name(String), muscles([String])
            init(from d: Decoder) throws {
                let c = try d.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .name(s) } else { self = .muscles(try c.decode([String].self)) }
            }
        }
        let url = Fixtures.directory.appendingPathComponent("exercise_muscles.json")
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        let theirs: [String: Set<Muscle>] = [
            "quadriceps": [.quads], "adductors": [.quads], "abductors": [.glutes], "glutes": [.glutes], "hamstrings": [.hamstrings], "calves": [.calves],
            "chest": [.upperChest, .midChest, .lowerChest], "shoulders": [.frontDelts, .sideDelts, .rearDelts], "triceps": [.triceps], "biceps": [.biceps],
            "forearms": [.forearms], "abdominals": [.abs, .obliques], "lats": [.lats], "middle back": [.lats, .traps, .rearDelts], "traps": [.traps],
            "lower back": [.lowerBack], "neck": []]
        var known = 0, main = 0, any = 0
        for row in file.exercises {
            guard case .name(let name) = row[0], case .muscles(let muscles) = row[1], let ours = ExerciseLibrary.muscles(for: name) else { continue }
            let want = muscles.reduce(into: Set<Muscle>()) { $0.formUnion(theirs[$1] ?? []) }
            known += 1
            if want.contains(ours[0]) { main += 1 }
            if !want.isDisjoint(with: ours) { any += 1 }
        }
        XCTAssertGreaterThan(file.exercises.count, 700)
        XCTAssertGreaterThan(Double(known) / Double(file.exercises.count), 0.9, "recognized \(known)")
        XCTAssertGreaterThan(Double(main) / Double(known), 0.82, "same main muscle \(main) of \(known)")
        XCTAssertGreaterThan(Double(any) / Double(known), 0.96, "muscle listed \(any) of \(known)")
    }

    func testEveryNameFindsItsOwnExercise() {
        for e in ExerciseLibrary.all {
            XCTAssertEqual(ExerciseLibrary.find(e.name)?.name, e.name)
            XCTAssertFalse(e.muscles.isEmpty, e.name)
            XCTAssertEqual(Set(e.muscles).count, e.muscles.count, e.name)
        }
        for k in CardioLibrary.all { XCTAssertEqual(CardioLibrary.find(k.name)?.name, k.name) }
    }

    func testTheMovementDecidesNotTheEquipment() {
        for (text, name) in ["incline curl": "Curl", "dumbbell curl over incline bench": "Curl", "side plank": "Side plank", "close-grip barbell bench press": "Close-grip bench press",
                             "stiff-legged dumbbell deadlift": "Romanian deadlift", "smith machine leg press": "Leg press", "Bulgarian split squats": "Bulgarian split squat",
                             "cable wrist curl": "Wrist curl", "seated calf raise": "Calf raise", "Upright Row": "Upright row", "tricep dips": "Bench dips", "Pull-Ups": "Pull-ups",
                             "Farmer's Walk": "Farmer's carry", "incline dumbbell bench press": "Incline dumbbell press", "reverse pec deck": "Reverse fly"] {
            XCTAssertEqual(ExerciseLibrary.find(text)?.name, name, text)
        }
        for food in ["chicken burrito", "protein shake", "greek yogurt", "throw a ball", "leg day"] { XCTAssertNil(ExerciseLibrary.find(food), food) }
    }

    /// name, sets, reps, pounds, hold seconds for every exercise in the text
    private func read(_ text: String) -> String {
        let q = QuickLogParser.parse(text, imperial: true)
        let parts = q.exercises.map { e -> String in
            if e.isCardio {
                return [e.name, e.minutes.map { "\(($0 * 100).rounded() / 100) min" }, e.distanceMeters.map { "\(Int($0.rounded())) m" }].compactMap { $0 }.joined(separator: " ")
            }
            return [e.name, "\(e.sets)x\(e.reps.map(String.init) ?? e.holdSeconds.map { "\($0)s" } ?? "?")", e.weightKg.map { "@\(Int(($0 / 0.45359237).rounded()))" }]
                .compactMap { $0 }.joined(separator: " ")
        }
        return (parts + q.unrecognized.map { "?\($0)" }).joined(separator: ", ")
    }

    func testReadsSetsHoweverTheyAreWritten() {
        for s in ["bench 4x8 at 185", "Bench press 4 x 8 185lbs", "bench 185 4x8", "4x8 bench 185", "bench 185x8x4", "bench 4x8x185", "bench 4 × 8 @185", "bench 4 sets of 8 at 185",
                  "bench 4 sets 8 reps 185", "4 sets of bench at 185 for 8 reps", "bench 4x8, 185 lb", "bench 4x8 at 185, 90s rest", "bench 4x8 185 rpe 8", "bench 4x8 weight 185"] {
            XCTAssertEqual(read(s), "Bench press 4x8 @185", s)
        }
        for (s, want) in [
            "bench press 135x10, 155x8, 185x5": "Bench press 1x10 @135, Bench press 1x8 @155, Bench press 1x5 @185",
            "bench 135x10 155x8": "Bench press 1x10 @135, Bench press 1x8 @155",
            "squat 135x5, 225x5, curls 3x12 at 30": "Squat 1x5 @135, Squat 1x5 @225, Curl 3x12 @30",
            "3x12 lateral raises with 20s": "Lateral raise 3x12 @20", "incline curl 3x10 30": "Curl 3x10 @30", "bench 3x8-10 at 155": "Bench press 3x8 @155",
            "deadlift 405x1": "Deadlift 1x1 @405", "dips 3x12 +45": "Dips 3x12 @45", "squat 5 sets": "Squat 5x?", "zottman press 3x10 at 50": "Zottman press 3x10 @50",
            "pull ups 10, 8, 6": "Pull-ups 1x10, Pull-ups 1x8, Pull-ups 1x6", "50 push ups": "Push-ups 1x50", "100 squats": "Squat 1x100",
            "plank 3x60 sec": "Plank 3x60s", "plank 3x60": "Plank 3x60s", "plank 2 min": "Plank 1x120s", "wall sit 60 sec": "Wall sit 1x60s",
            "superset curls and lateral raises 3x12 at 25": "Curl 3x12 @25, Lateral raise 3x12 @25", "clean and jerk 5x3 at 135": "Clean and jerk 5x3 @135",
        ] { XCTAssertEqual(read(s), want, s) }
    }

    func testReadsCardio() {
        for (s, want) in [
            "ran 3 miles in 27:30": "Run 27.5 min 4828 m", "run 5k": "Run 5000 m", "800m run in 3:10": "Run 3.17 min 800 m", "30m run": "Run 30.0 min", "run 6x400m": "Run 2400 m",
            "rowed 2000m in 8 min": "Rowing 8.0 min 2000 m", "row 20 min": "Rowing 20.0 min", "1,500 m swim": "Swim 1500 m", "20 min incline walk": "Walk 20.0 min",
            "stairmaster 15 min": "Stair climber 15.0 min", "biked 1h30m": "Bike 90.0 min", "yoga 45 min": "Yoga 45.0 min", "basketball 1 hour": "Basketball 60.0 min",
            "jump rope 10 min": "Jump rope 10.0 min", "hike 5 miles": "Hike 8047 m", "ran for an hour": "Run 60.0 min",
        ] { XCTAssertEqual(read(s), want, s) }
    }

    func testDoesNotInventWorkouts() {
        for s in ["Fairlife shake 30g", "2 eggs and toast", "chips and dip 3", "crunch bar", "chicken breast 6 oz", "greek yogurt 170g", "squat 225", "4x8 at 185", "2 bananas"] {
            XCTAssertEqual(read(s), "?\(s)")
        }
    }
}
