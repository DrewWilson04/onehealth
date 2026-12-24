import Foundation

/// Amounts in grams, except calories (kcal) and sodium (mg).
public struct Nutrients: Sendable, Hashable {
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    public var fiber: Double?
    public var sugar: Double?
    public var sodium: Double?

    public init(kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double? = nil, sugar: Double? = nil, sodium: Double? = nil) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
        self.sugar = sugar
        self.sodium = sodium
    }

    public func scaled(_ k: Double) -> Nutrients {
        Nutrients(kcal: kcal * k, protein: protein * k, carbs: carbs * k, fat: fat * k,
                  fiber: fiber.map { $0 * k }, sugar: sugar.map { $0 * k }, sodium: sodium.map { $0 * k })
    }
}

/// A food found in a public database.
public struct FoodItem: Sendable, Hashable, Identifiable {
    public enum Source: String, Sendable { case usda, openFoodFacts }
    public enum Unit: String, Sendable {
        case gram, milliliter
        /// The label only gives values per serving, with no weight.
        case serving
    }

    public var id: String
    public var name: String
    public var brand: String?
    public var barcode: String?
    public var source: Source
    /// A whole food like "Banana, raw", not a packaged product.
    public var isGeneric: Bool
    public var unit: Unit
    /// Nutrients in `baseAmount` of `unit` (100 g, 100 ml or 1 serving).
    public var base: Nutrients
    public var baseAmount: Double
    /// One serving, in `unit`.
    public var servingAmount: Double?
    /// "1 bottle", "1 cup".
    public var servingText: String?

    public init(id: String, name: String, brand: String? = nil, barcode: String? = nil, source: Source, isGeneric: Bool = false,
                unit: Unit = .gram, base: Nutrients, baseAmount: Double = 100, servingAmount: Double? = nil, servingText: String? = nil) {
        self.id = id
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.source = source
        self.isGeneric = isGeneric
        self.unit = unit
        self.base = base
        self.baseAmount = baseAmount
        self.servingAmount = servingAmount
        self.servingText = servingText
    }

    public func nutrients(amount: Double) -> Nutrients { base.scaled(baseAmount > 0 ? amount / baseAmount : 0) }
    public var perServing: Nutrients? { servingAmount.map(nutrients(amount:)) }

    /// False for typing mistakes: more than pure fat could hold, or a whole
    /// bottle's numbers entered as if they were for 100 g.
    public var isPlausible: Bool {
        if unit != .serving {
            let k = baseAmount / 100
            guard base.kcal <= 905 * k, base.protein + base.carbs + base.fat <= 106 * k else { return false }
        }
        return (perServing?.protein ?? 0) <= 90
    }

    /// "Fairlife Nutrition plan" without saying the brand twice.
    public var fullName: String {
        guard let brand, !brand.isEmpty, name.range(of: brand, options: .caseInsensitive) == nil else { return name }
        return "\(brand) \(name)"
    }
}

/// What someone typed to find a food: "Fairlife shake 30g", "2 eggs", "chicken breast 6 oz".
public struct FoodQuery: Sendable, Hashable {
    /// Words to search for, without amounts.
    public var terms: String
    /// "2 eggs" → 2.
    public var count: Double?
    /// A weight, in grams.
    public var grams: Double?
    /// A volume, in milliliters.
    public var milliliters: Double?
    /// "30g protein". A plain "30g" can mean this too; see `portion(of:)`.
    public var protein: Double?

    public init(_ text: String) {
        var s = " " + text.lowercased().replacingOccurrences(of: "protien", with: "protein") + " "
        func take(_ p: String) -> [String?]? {
            guard let g = QuickLogParser.match(p, s), let whole = g[0], let r = s.range(of: whole) else { return nil }
            s.replaceSubrange(r, with: " ")
            return g
        }
        let n = #"(?<![\d.])(\d+(?:\.\d+)?)"#
        // The word "protein" stays in the search: it's usually part of the name.
        if let g = QuickLogParser.match(n + #"\s*(?:g|grams?)\s*(?:of\s*)?protein\b"#, s), let v = g[1].flatMap(Double.init) {
            protein = v
            _ = take(n + #"\s*(?:g|grams?)(?=\s*(?:of\s*)?protein\b)"#)
        }
        if let g = take(n + #"\s*(ml|millilit(?:er|re)s?|l|lit(?:er|re)s?|fl\.? ?oz|fluid ounces?)\b"#), let v = g[1].flatMap(Double.init), let u = g[2] {
            milliliters = u.hasPrefix("ml") || u.hasPrefix("milli") ? v : u.hasPrefix("l") ? v * 1000 : v * 29.5735295625
        } else if let g = take(n + #"\s*(kg|kilos?|g|grams?|oz|ounces?|lbs?|pounds?)\b"#), let v = g[1].flatMap(Double.init), let u = g[2] {
            if u.hasPrefix("oz") || u.hasPrefix("ounce") {
                // "16 oz" of a drink is a volume; the food decides later.
                grams = v * 28.349523125
                milliliters = v * 29.5735295625
            } else {
                grams = u.hasPrefix("k") ? v * 1000 : u.hasPrefix("g") ? v : v * 453.59237
            }
        }
        if let g = take(#"^\s*(\d+(?:\.\d+)?|half an?|half|an?|one|two|three|four|five|six)\s+"#), let w = g[1] {
            let words = ["half a": 0.5, "half an": 0.5, "half": 0.5, "a": 1.0, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6]
            count = Double(w) ?? words[w]
        }
        let skip: Set<String> = ["of", "cup", "cups", "slice", "slices", "serving", "servings", "bowl", "glass", "glasses", "bottle", "bottles", "can", "cans",
                                 "piece", "pieces", "scoop", "scoops", "i", "had", "ate", "drank", "my", "the", "some", "a", "an", "with", "and"]
        terms = s.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'%&")).inverted)
            .filter { !$0.isEmpty && !skip.contains($0) }.joined(separator: " ")
    }

    public var words: [String] { terms.split(separator: " ").map(String.init) }

    /// Does the number in the text describe this food's protein? "Fairlife shake
    /// 30g" means the 30 g protein shake, not 30 g of shake.
    public func namesProtein(of f: FoodItem) -> Bool {
        guard let p = f.perServing?.protein, p >= 5 else { return false }
        if let protein { return abs(p - protein) <= 1.5 }
        guard let grams, milliliters == nil, grams <= 80 else { return false }
        return abs(p - grams) <= 1.5
    }

    /// How much of the food to log, in the food's own unit.
    public func portion(of f: FoodItem) -> Double {
        let one = f.servingAmount ?? f.baseAmount
        if !namesProtein(of: f) {
            if f.unit == .milliliter, let v = milliliters ?? grams { return v * (count ?? 1) }
            if f.unit == .gram, let v = grams ?? milliliters { return v * (count ?? 1) }
        }
        // Without a known serving, "2" of something means nothing we can use.
        return one * (f.servingAmount == nil ? 1 : count ?? 1)
    }

    private static func covers(_ text: String, _ w: String) -> Bool {
        text.split { !$0.isLetter && !$0.isNumber }.contains { t in
            t == w || t == w + "s" || t + "s" == w || t == w + "es" || t + "es" == w || (w.count >= 4 && t.hasPrefix(w))
        }
    }

    /// How many of the words the food's name and brand have, 0 to 1.
    func coverage(_ f: FoodItem) -> Double {
        let text = "\(f.name) \(f.brand ?? "")".lowercased()
        return Double(words.filter { Self.covers(text, $0) }.count) / Double(max(1, words.count))
    }

    /// Is this surely what was typed? If not, another database is worth asking.
    public func isAnswered(by f: FoodItem) -> Bool {
        guard coverage(f) == 1 else { return false }
        let mayMeanProtein = protein != nil || (milliliters == nil && (20...60).contains(grams ?? 0))
        return !mayMeanProtein || f.isGeneric || namesProtein(of: f)
    }

    /// Best matches first, without repeats, mistakes or entries that have no nutrition.
    public func rank(_ foods: [FoodItem], limit: Int = 25) -> [FoodItem] {
        scored(foods).prefix(limit).map(\.food)
    }

    func scored(_ foods: [FoodItem]) -> [(food: FoodItem, score: Double)] {
        guard !words.isEmpty else { return foods.filter(\.isPlausible).map { ($0, 0) } }
        var seen = Set<String>()
        return foods.enumerated().compactMap { i, f -> (food: FoodItem, score: Double)? in
            guard f.isPlausible, f.base.kcal > 0 || f.base.protein + f.base.carbs + f.base.fat > 0 || f.name.lowercased().contains("water") else { return nil }
            let hits = coverage(f)
            guard hits > 0 else { return nil }
            var score = hits - Double(i) * 0.002
            if namesProtein(of: f) { score += 0.6 }
            if hits == 1, f.isGeneric { score += Self.covers(String(f.name.lowercased().prefix { $0 != "," && $0 != " " }), words[0]) ? 0.3 : 0.1 }
            if f.servingAmount != nil { score += 0.03 }
            return (f, score)
        }
        .sorted { $0.1 > $1.1 }
        .filter { seen.insert("\($0.0.fullName.lowercased())|\(Int(($0.0.perServing ?? $0.0.base).kcal.rounded()))").inserted }
    }
}
