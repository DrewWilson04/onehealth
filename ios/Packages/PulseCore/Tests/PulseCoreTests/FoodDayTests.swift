import XCTest
@testable import PulseCore

final class FoodDayTests: XCTestCase {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    let day = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400))

    func sample(_ id: String, _ m: MetricID, _ v: Double, hour: Double, food: String? = nil, meal: String? = nil, app: String = "com.pulse") -> Sample {
        var meta: [String: String] = [:]
        meta[FoodDay.nameKey] = food
        meta[FoodDay.mealKey] = meal
        let t = day.addingTimeInterval(hour * 3600)
        return Sample(id: id, type: m, value: v, unit: m == .dietaryEnergy ? .kcal : .gram, start: t, end: t,
                      source: SourceRef(bundleId: app, name: app), metadata: meta)
    }

    func testPutsAFoodBackTogether() {
        let foods = FoodDay.foods([
            .dietaryEnergy: [sample("e2", .dietaryEnergy, 95, hour: 15, food: "Apple"), sample("e1", .dietaryEnergy, 150, hour: 9, food: "Shake", meal: "snack")],
            .protein: [sample("p1", .protein, 30, hour: 9, food: "Shake")],
            .carbohydrates: [sample("c2", .carbohydrates, 25, hour: 15, food: "Apple"), sample("c1", .carbohydrates, 4, hour: 9, food: "Shake")],
            .sodium: [sample("s1", .sodium, 230, hour: 9, food: "Shake")],
        ], calendar: cal)
        XCTAssertEqual(foods.map(\.name), ["Shake", "Apple"], "in the order eaten")
        XCTAssertEqual(foods[0].nutrients, Nutrients(kcal: 150, protein: 30, carbs: 4, fat: 0, sodium: 230))
        XCTAssertEqual(foods[0].parts, [.dietaryEnergy: "e1", .protein: "p1", .carbohydrates: "c1", .sodium: "s1"])
        XCTAssertEqual(foods[0].meal, .snack, "the meal picked when logging wins")
        XCTAssertEqual(foods[1].nutrients.protein, 0)
        XCTAssertEqual(foods[1].meal, .snack)
    }

    func testTwoOfTheSameFoodAndOtherAppsStayApart() {
        let foods = FoodDay.foods([
            .dietaryEnergy: [sample("a", .dietaryEnergy, 70, hour: 12, food: "Egg"), sample("b", .dietaryEnergy, 70, hour: 12, food: "Egg"),
                             sample("x", .dietaryEnergy, 600, hour: 12, app: "com.other")],
            .protein: [sample("pa", .protein, 6, hour: 12, food: "Egg"), sample("pb", .protein, 6, hour: 12, food: "Egg"),
                       sample("px", .protein, 40, hour: 12, app: "com.other")],
        ], calendar: cal)
        XCTAssertEqual(foods.count, 3)
        XCTAssertEqual(Set(foods.compactMap { $0.parts[.protein] }), ["pa", "pb", "px"])
        XCTAssertEqual(foods.first { $0.id == "x" }?.nutrients.protein, 40)
        XCTAssertNil(foods.first { $0.id == "x" }?.name)
        XCTAssertEqual(foods.first { $0.id == "x" }?.meal, .lunch, "guessed from the time")
        XCTAssertEqual(FoodDay.foods([:], calendar: cal), [])
    }
}
