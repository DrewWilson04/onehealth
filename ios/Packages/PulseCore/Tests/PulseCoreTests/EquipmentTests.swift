import XCTest
@testable import PulseCore

final class EquipmentTests: XCTestCase {
    private func labels(_ text: String) -> [String?] {
        QuickLogParser.parse(text, imperial: true).exercises.map { $0.shownEquipment?.label }
    }

    func testTypedEquipmentWins() {
        XCTAssertEqual(labels("db bench 4x8 at 60"), ["db"])
        XCTAssertEqual(labels("dumbbell bench press 4x8 at 60"), ["db"])
        XCTAssertEqual(labels("smith machine squat 4x8 at 185"), ["m"])
        XCTAssertEqual(labels("cable curl 3x12 at 40"), ["m"])
        XCTAssertEqual(labels("barbell curl 3x10 at 65"), ["bb"])
        XCTAssertEqual(labels("kettlebell press 3x8 at 50"), [nil])
    }

    func testUsualEquipmentWhenNotTyped() {
        XCTAssertEqual(labels("Bench 4x8 at 185, lat pulldown 3x10 at 140, lateral raise 3x15 at 20"), ["bb", "m", "db"])
        // Done too many ways to guess.
        XCTAssertEqual(labels("curl 3x10 at 30"), [nil])
    }

    func testEveryUsualNameIsInTheLibrary() {
        for name in ["Bench press", "Hip adduction", "Goblet squat", "Snatch"] { XCTAssertNotNil(Equipment.usual(for: name), name) }
    }

    func testCarriesOnAndSupersets() {
        XCTAssertEqual(labels("db bench 60x10, 70x8"), ["db", "db"])
        XCTAssertEqual(labels("lateral raise and barbell curl 3x12 at 20"), ["db", "bb"])
    }

    func testOldWorkoutsStillLoadAndChoiceIsKept() throws {
        let old = #"[{"id":"a","exercise":"Bench press","reps":8,"weightKg":80}]"#
        XCTAssertEqual(ExerciseSet.decode(old).first?.weightKg, 80)
        XCTAssertNil(ExerciseSet.decode(old).first?.equipment)
        let sets = [ExerciseSet(exercise: "Bench press", reps: 8, weightKg: 30, equipment: .dumbbell)]
        XCTAssertEqual(ExerciseSet.decode(ExerciseSet.encode(sets)).first?.equipment, .dumbbell)

        var e = GymExercise(name: "Bench press", reps: 8, weightKg: 80, muscles: [.midChest])
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as! [String: Any]
        json["equipment"] = nil
        let loaded = try JSONDecoder().decode(GymExercise.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(loaded.shownEquipment, .barbell)
        e.equipment = .other
        XCTAssertNil(e.shownEquipment?.label)
    }
}
