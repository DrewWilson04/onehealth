import XCTest
@testable import PulseCore

final class FoodTests: XCTestCase {
    // Shaped like the documented responses. Numbers for the shake match its label (150 kcal, 30 g protein per 340 ml bottle).
    let usda = Data(#"""
    {"totalHits":3,"foods":[
     {"fdcId":1,"description":"PROTEIN SHAKE POWDER","dataType":"Branded","brandOwner":"Other Co","gtinUpc":"00012345678905","servingSize":30.0,"servingSizeUnit":"GRM",
      "foodNutrients":[{"nutrientId":1003,"value":70.0},{"nutrientId":1008,"value":380}]},
     {"fdcId":2,"description":"NUTRITION PLAN SHAKE, CHOCOLATE","dataType":"Branded","brandOwner":"Fairlife, LLC","brandName":"FAIRLIFE","gtinUpc":"811620022187",
      "servingSize":340.0,"servingSizeUnit":"MLT","householdServingFullText":"1 BOTTLE",
      "foodNutrients":[{"nutrientId":1003,"nutrientName":"Protein","unitName":"G","value":8.82},{"nutrientId":1004,"value":0.74},{"nutrientId":1005,"value":1.18},
       {"nutrientId":1008,"unitName":"KCAL","value":44.0},{"nutrientId":1093,"unitName":"MG","value":68.0},{"nutrientId":2000,"value":0.59}]},
     {"fdcId":3,"description":"Milk, whole","dataType":"Foundation","foodNutrients":[{"nutrientId":1003,"value":3.27},{"nutrientId":1004,"value":3.2},{"nutrientId":1005,"value":4.63},{"nutrientId":2048,"value":60.0}],
      "foodMeasures":[{"disseminationText":"Quantity not specified","gramWeight":244},{"disseminationText":"1 cup","gramWeight":244.0}]}]}
    """#.utf8)

    func testShakeNamedByItsProtein() throws {
        let q = FoodQuery("Fairlife shake 30g")
        XCTAssertEqual(q.terms, "fairlife shake")
        let ranked = q.rank(try USDAFoods.decode(usda))
        let f = try XCTUnwrap(ranked.first)
        XCTAssertEqual(f.fullName, "Fairlife Nutrition plan shake, chocolate")
        XCTAssertEqual(f.servingText, "1 bottle")
        XCTAssertEqual(q.portion(of: f), 340, "30g names the shake, it isn't how much was drunk")
        let n = f.nutrients(amount: q.portion(of: f))
        XCTAssertEqual(n.kcal, 150, accuracy: 1)
        XCTAssertEqual(n.protein, 30, accuracy: 0.1)
        XCTAssertEqual(FoodQuery("2 fairlife 30g protein shakes").portion(of: f), 680)
        XCTAssertEqual(FoodQuery("fairlife 8 fl oz").portion(of: f), 236.6, accuracy: 0.1)
        XCTAssertFalse(ranked.contains { $0.name.hasPrefix("Milk") })
    }

    func testAmounts() throws {
        func q(_ s: String) -> FoodQuery { FoodQuery(s) }
        XCTAssertEqual(q("chicken breast 6 oz").terms, "chicken breast")
        XCTAssertEqual(q("chicken breast 6 oz").grams!, 170.1, accuracy: 0.1)
        XCTAssertEqual(q("greek yogurt 170g").grams, 170)
        XCTAssertEqual(q("2 eggs").count, 2)
        XCTAssertEqual(q("2 eggs").terms, "eggs")
        XCTAssertEqual(q("a banana").terms, "banana")
        XCTAssertEqual(q("half an avocado").count, 0.5)
        XCTAssertEqual(q("7up 12 fl oz").terms, "7up")
        XCTAssertEqual(q("1 cup of rice").terms, "rice")

        let milk = try USDAFoods.decode(usda)[2]
        XCTAssertTrue(milk.isGeneric)
        XCTAssertEqual(milk.base.kcal, 60, "falls back to calculated energy")
        XCTAssertEqual(milk.servingAmount, 244)
        XCTAssertEqual(q("2 cups milk").portion(of: milk), 488)
        XCTAssertEqual(q("milk 100g").portion(of: milk), 100)
    }

    func testRankingDropsRepeatsAndEmptyEntries() {
        func f(_ id: String, _ name: String, kcal: Double, generic: Bool = false) -> FoodItem {
            FoodItem(id: id, name: name, source: .usda, isGeneric: generic, base: Nutrients(kcal: kcal, protein: 1, carbs: 20, fat: 0))
        }
        var empty = f("e", "Banana", kcal: 0)
        empty.base = Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0)
        let r = FoodQuery("banana").rank([f("1", "Banana chips", kcal: 500), f("2", "Banana chips", kcal: 500), empty, f("3", "Bananas, raw", kcal: 89, generic: true), f("4", "Apple", kcal: 50)])
        XCTAssertEqual(r.map(\.id), ["3", "1"])
    }

    func testOpenFoodFacts() throws {
        let found = Data(#"""
        {"code":"0811620022187","status":1,"product":{"code":"0811620022187","product_name":"Chocolate shake","brands":"Fairlife, Core Power","serving_size":"1 bottle (340 ml)","serving_quantity":"340",
         "nutriments":{"energy-kcal_100g":44.1,"proteins_100g":"8.8","carbohydrates_100g":1.2,"fat_100g":0.7,"sodium_100g":0.068,"sugars_100g":0.6}}}
        """#.utf8)
        let f = try XCTUnwrap(OpenFoodFacts.decodeProduct(found))
        XCTAssertEqual(f.unit, .milliliter)
        XCTAssertEqual(f.brand, "Fairlife")
        XCTAssertEqual(f.perServing!.protein, 29.9, accuracy: 0.1)
        XCTAssertEqual(f.base.sodium!, 68, accuracy: 0.001)

        let serving = Data(#"{"code":"1","product":{"product_name":"Bar","nutriments":{"energy-kcal_serving":200,"proteins_serving":20}}}"#.utf8)
        let bar = try XCTUnwrap(OpenFoodFacts.decodeProduct(serving))
        XCTAssertEqual(bar.unit, .serving)
        XCTAssertEqual(FoodQuery("2 bars").portion(of: bar), 2)
        XCTAssertEqual(bar.nutrients(amount: 2).kcal, 400)

        XCTAssertNil(try OpenFoodFacts.decodeProduct(Data(#"{"code":"1","status":0,"status_verbose":"product not found"}"#.utf8)))
        XCTAssertNil(try OpenFoodFacts.decodeProduct(Data(#"{"code":"1","product":{"product_name":"No facts","nutriments":{}}}"#.utf8)))
        XCTAssertEqual(try OpenFoodFacts.decodeSearch(Data(#"{"hits":[{"code":"5","product_name":"Oats","brands":["Quaker"],"nutriments":{"energy_100g":1569}}]}"#.utf8)).first!.base.kcal, 375, accuracy: 0.1)
    }

    /// Real kinds of mistakes seen in the databases.
    func testSkipsImpossibleEntriesAndKnowsWhenToAskElsewhere() throws {
        let hits = Data(#"""
        {"hits":[
         {"code":"1","product_name":"Fairlife protein  shake","serving_quantity":340.0,"serving_quantity_unit":"g","serving_size":"340.0g","nutriments":{"energy-kcal_100g":150.0,"proteins_100g":30.0,"carbohydrates_100g":3.0,"fat_100g":1.5}},
         {"code":"2","product_name":"Fairlife core power shake","serving_quantity":414.0,"nutriments":{"energy-kcal_100g":23000.0,"proteins_100g":4200.0}},
         {"code":"3","product_name":"Fairlife Nutrition Chocolate Shake","brands":["xx:fairlife"],"serving_quantity":340.0,"serving_quantity_unit":"ml","serving_size":"1 bottle (340 ml)","nutriments":{"energy-kcal_100g":44.1,"proteins_100g":8.82}},
         {"code":"4","product_name":"fairlife shake","nutriments":{}}]}
        """#.utf8)
        let q = FoodQuery("Fairlife shake 30g")
        let ranked = q.rank(try OpenFoodFacts.decodeSearch(hits))
        XCTAssertEqual(ranked.map(\.id), ["off-3"])
        XCTAssertEqual(ranked[0].brand, "fairlife")
        XCTAssertTrue(q.isAnswered(by: ranked[0]))
        let milk = FoodItem(id: "m", name: "Fairlife milk", source: .usda, base: Nutrients(kcal: 50, protein: 5.4, carbs: 2.5, fat: 2), servingAmount: 240)
        XCTAssertFalse(q.isAnswered(by: milk))
        XCTAssertTrue(FoodQuery("fairlife milk").isAnswered(by: milk))
        XCTAssertEqual(FoodQuery("fairlife protien shake").terms, "fairlife protein shake")
        XCTAssertTrue(USDAFoods.searchURL("eggs", branded: false, key: "k")!.absoluteString.contains("Survey%20%28FNDDS%29"))
    }

    func testBarcodes() {
        XCTAssertEqual(Barcode.normalize("811620022187"), "0811620022187")
        XCTAssertEqual(Barcode.normalize("3017620422003"), "3017620422003")
        XCTAssertEqual(Barcode.normalize("0 36000 29145 2"), "0036000291452")
        XCTAssertNil(Barcode.normalize("3017620422004"), "wrong check digit")
        XCTAssertNil(Barcode.normalize("12345"))
        XCTAssertNil(Barcode.normalize("https://example.com/3017620422003"))
        XCTAssertEqual(Barcode.normalizeUPCE("04252614"), "0042100005264")
        XCTAssertTrue(Barcode.same("00811620022187", "811620022187"))
        XCTAssertFalse(Barcode.same("000", "0"))
    }
}
