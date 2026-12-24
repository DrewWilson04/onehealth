import Foundation

/// USDA FoodData Central: whole foods and US branded products, public domain.
public enum USDAFoods {
    public static func searchURL(_ query: String, branded: Bool, key: String, limit: Int = 50) -> URL? {
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")!
        // One dataType each: the service often answers 400 to a comma-separated list.
        let types = branded ? ["Branded"] : ["Foundation", "SR Legacy", "Survey (FNDDS)"]
        c.queryItems = [URLQueryItem(name: "api_key", value: key), URLQueryItem(name: "query", value: query),
                        URLQueryItem(name: "pageSize", value: "\(limit)")] + types.map { URLQueryItem(name: "dataType", value: $0) }
        // The service refuses plain brackets, which URLComponents leaves in.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        return c.url
    }

    private struct Response: Decodable { var foods: [Food]? }
    private struct Food: Decodable {
        struct Nutrient: Decodable { var nutrientId: Int?; var value: Double? }
        struct Measure: Decodable { var disseminationText: String?; var gramWeight: Double? }
        var fdcId: Int
        var description: String
        var dataType: String?
        var brandOwner: String?
        var brandName: String?
        var gtinUpc: String?
        var servingSize: Double?
        var servingSizeUnit: String?
        var householdServingFullText: String?
        var foodNutrients: [Nutrient]?
        var foodMeasures: [Measure]?
    }

    /// Search results give nutrients per 100 g or 100 ml.
    public static func decode(_ data: Data) throws -> [FoodItem] {
        try (JSONDecoder().decode(Response.self, from: data).foods ?? []).map { f in
            var n: [Int: Double] = [:]
            for x in f.foodNutrients ?? [] { if let id = x.nutrientId, let v = x.value, n[id] == nil { n[id] = v } }
            let protein = n[1003] ?? 0, fat = n[1004] ?? 0, carbs = n[1005] ?? 0
            // Some whole foods only list calculated energy.
            let kcal = n[1008] ?? n[2048] ?? n[2047] ?? n[1062].map { $0 / 4.184 } ?? (protein * 4 + carbs * 4 + fat * 9)
            let unit = f.servingSizeUnit?.lowercased() ?? ""
            let liquid = unit.hasPrefix("ml")
            var serving = f.servingSize.flatMap { $0 > 0 && (liquid || unit.hasPrefix("g")) ? $0 : nil }
            // Trade codes for ounces: "8 OZA".
            var text = f.householdServingFullText.flatMap { $0.isEmpty ? nil : $0.lowercased() }?
                .replacingOccurrences(of: "oza", with: "fl oz").replacingOccurrences(of: "onz", with: "oz")
            if serving == nil, let m = f.foodMeasures?.first(where: { ($0.gramWeight ?? 0) > 0 && $0.disseminationText?.lowercased().hasPrefix("quantity") == false }) {
                serving = m.gramWeight
                text = m.disseminationText?.lowercased()
            }
            let branded = f.dataType == "Branded"
            return FoodItem(id: "usda-\(f.fdcId)", name: tidy(f.description), brand: (f.brandName ?? f.brandOwner).map(brand), barcode: f.gtinUpc, source: .usda,
                            isGeneric: !branded, unit: liquid ? .milliliter : .gram,
                            base: Nutrients(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: n[1079], sugar: n[2000] ?? n[1063], sodium: n[1093]),
                            servingAmount: serving, servingText: text)
        }
    }

    /// "NUTRITION PLAN, CHOCOLATE" → "Nutrition plan, chocolate". Mixed case is left alone.
    private static func tidy(_ s: String) -> String {
        guard !s.contains(where: \.isLowercase) else { return s }
        let l = s.lowercased()
        return l.prefix(1).uppercased() + l.dropFirst()
    }

    private static func brand(_ s: String) -> String {
        guard !s.contains(where: \.isLowercase), s.count > 4 else { return s }
        return s.lowercased().split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

/// Open Food Facts: packaged products from around the world, entered by volunteers.
/// Open Database License: credit it wherever its data is shown, and don't mix it
/// into another database.
public enum OpenFoodFacts {
    private static let fields = "code,product_name,brands,serving_size,serving_quantity,serving_quantity_unit,nutriments"

    public static func productURL(_ barcode: String) -> URL? {
        URL(string: "https://world.openfoodfacts.org/api/v2/product/\(barcode).json?fields=\(fields)")
    }

    public static func searchURL(_ query: String, limit: Int = 24) -> URL? {
        var c = URLComponents(string: "https://search.openfoodfacts.org/search")!
        c.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "langs", value: "en"), URLQueryItem(name: "page_size", value: "\(limit)"),
                        URLQueryItem(name: "fields", value: fields)]
        return c.url
    }

    /// Nil when the product isn't in the database or has no nutrition facts yet.
    public static func decodeProduct(_ data: Data) throws -> FoodItem? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let p = root["product"] as? [String: Any] else { return nil }
        return item(p, code: root["code"] as? String)
    }

    public static func decodeSearch(_ data: Data) throws -> [FoodItem] {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((root?["hits"] ?? root?["products"]) as? [[String: Any]] ?? []).compactMap { item($0, code: nil) }
    }

    private static func item(_ p: [String: Any], code: String?) -> FoodItem? {
        // Volunteers' numbers arrive as numbers or as text.
        func num(_ v: Any?) -> Double? { (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? String).flatMap(Double.init) }
        let n = p["nutriments"] as? [String: Any] ?? [:]
        func nutrients(_ per: String) -> Nutrients? {
            func v(_ k: String) -> Double? { num(n["\(k)_\(per)"]).flatMap { $0 >= 0 ? $0 : nil } }
            let protein = v("proteins"), carbs = v("carbohydrates"), fat = v("fat")
            guard let kcal = v("energy-kcal") ?? v("energy").map({ $0 / 4.184 }) ?? (protein != nil && carbs != nil && fat != nil ? protein! * 4 + carbs! * 4 + fat! * 9 : nil)
            else { return nil }
            // Sodium is in grams here.
            return Nutrients(kcal: kcal, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0, fiber: v("fiber"), sugar: v("sugars"), sodium: v("sodium").map { $0 * 1000 })
        }
        guard let id = (p["code"] as? String) ?? code else { return nil }
        // Search answers mark the language: "xx:fairlife".
        let brands = ((p["brands"] as? [String])?.first ?? (p["brands"] as? String)?.split(separator: ",").first.map(String.init))
            .map { $0.replacingOccurrences(of: "^[a-z]{2}:", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        let name = (p["product_name"] as? String)?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        let title = name.isEmpty ? brands ?? "" : name
        guard !title.isEmpty else { return nil }
        let text = (p["serving_size"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let quantity = num(p["serving_quantity"]).flatMap { $0 > 0 ? $0 : nil }
        let liquid = (p["serving_quantity_unit"] as? String)?.lowercased() == "ml" || text.map { QuickLogParser.match(#"\d\s*(?:ml|cl|fl)"#, $0) != nil } == true

        if let base = nutrients("100g") {
            return FoodItem(id: "off-\(id)", name: title, brand: brands, barcode: id, source: .openFoodFacts, unit: liquid ? .milliliter : .gram, base: base,
                            servingAmount: quantity, servingText: text)
        }
        guard let base = nutrients("serving") else { return nil }
        return FoodItem(id: "off-\(id)", name: title, brand: brands, barcode: id, source: .openFoodFacts, unit: .serving, base: base, baseAmount: 1,
                        servingAmount: 1, servingText: text)
    }
}
