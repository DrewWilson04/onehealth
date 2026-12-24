import XCTest
@testable import PulseCore

final class FoodMatchTests: XCTestCase {
    private func food(_ id: String, _ name: String, _ brand: String? = nil, _ source: FoodItem.Source, _ n: (Double, Double, Double, Double), generic: Bool = false) -> FoodItem {
        FoodItem(id: id, name: name, brand: brand, source: source, isGeneric: generic, base: Nutrients(kcal: n.0, protein: n.1, carbs: n.2, fat: n.3))
    }

    func testAgreedFoodComesFirstOnce() {
        let out = FoodQuery("banana").combine(
            usda: [food("u1", "Banana chips", nil, .usda, (519, 2.3, 58, 34), generic: true), food("u2", "Bananas, raw", nil, .usda, (89, 1.1, 22.8, 0.3), generic: true)],
            openFoodFacts: [food("o1", "Banana split", "Acme", .openFoodFacts, (210, 3, 30, 9)), food("o2", "Banana", "Chiquita", .openFoodFacts, (90, 1.2, 20, 0.2))])
        XCTAssertEqual(out.first?.id, "u2")
        XCTAssertEqual(out.filter(\.isConfirmed).map(\.id), ["u2"])
        XCTAssertFalse(out.contains { $0.id == "o2" }, "its twin isn't listed again")
        XCTAssertEqual(Set(out.map(\.id)), ["u1", "u2", "o1"])
    }

    func testAgreeingOnAnotherFoodDoesNotLead() {
        let out = FoodQuery("banana").combine(
            usda: [food("u1", "Banana chips", "Mariani", .usda, (520, 2.3, 58, 33)), food("u2", "Bananas, raw", nil, .usda, (89, 1.1, 22.8, 0.3), generic: true)],
            openFoodFacts: [food("o1", "Banana chips", nil, .openFoodFacts, (519, 2.3, 58, 33))])
        XCTAssertEqual(out.first?.id, "u2")
        XCTAssertFalse(out.contains(where: \.isConfirmed))
    }

    func testAsksForEachKindOfFoodSeparately() {
        let url = USDAFoods.searchURL("banana", branded: false, key: "K")!.absoluteString
        XCTAssertEqual(url.components(separatedBy: "dataType=").count - 1, 3)
        XCTAssertTrue(url.contains("%28FNDDS%29"))
    }

    func testDifferentNumbersOrBrandsDoNotConfirm() {
        let q = FoodQuery("greek yogurt")
        XCTAssertFalse(q.combine(usda: [food("u", "Greek yogurt", "Chobani", .usda, (59, 10, 3.6, 0.4))],
                                 openFoodFacts: [food("o", "Greek yogurt", "Chobani", .openFoodFacts, (97, 9, 4, 5))]).contains(where: \.isConfirmed))
        XCTAssertFalse(q.combine(usda: [food("u", "Greek yogurt", "Chobani", .usda, (59, 10, 3.6, 0.4))],
                                 openFoodFacts: [food("o", "Greek yogurt", "Fage", .openFoodFacts, (59, 10, 3.6, 0.4))]).contains(where: \.isConfirmed))
    }

    func testClosestMatchLeadsWhenTheyDisagree() {
        let out = FoodQuery("fairlife protein shake").combine(
            usda: [food("u", "Protein shake", "Acme", .usda, (60, 10, 3, 1))],
            openFoodFacts: [food("o", "Fairlife protein shake", nil, .openFoodFacts, (44, 8.8, 1, 0.7))])
        XCTAssertEqual(out.map(\.id), ["o", "u"])
        XCTAssertFalse(out[0].isConfirmed)
    }

    func testNumbersThatStandAloneRankLower() {
        // A bottle's numbers entered as if for 100 g.
        let out = FoodQuery("fairlife protein shake").combine(usda: [], openFoodFacts: [
            food("wrong", "Fairlife protein shake", nil, .openFoodFacts, (150, 30, 4, 2.5)),
            food("a", "Fairlife vanilla protein shake", nil, .openFoodFacts, (44, 8.8, 1.2, 0.7)),
            food("b", "Fairlife chocolate protein shake", nil, .openFoodFacts, (44, 8.8, 1.2, 0.7))])
        XCTAssertEqual(out.last?.id, "wrong")
    }

    func testOneDatabaseAlone() {
        let out = FoodQuery("oats").combine(usda: [food("u", "Oats", nil, .usda, (379, 13, 68, 6.5), generic: true)], openFoodFacts: [])
        XCTAssertEqual(out.map(\.id), ["u"])
        XCTAssertFalse(out[0].isConfirmed)
        XCTAssertTrue(FoodQuery("oats").combine(usda: [], openFoodFacts: []).isEmpty)
    }
}
