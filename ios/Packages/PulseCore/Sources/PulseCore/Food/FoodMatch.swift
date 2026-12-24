import Foundation

/// A search result, and whether both food databases back it up.
public struct FoodMatch: Sendable, Hashable, Identifiable {
    public var food: FoodItem
    /// USDA and Open Food Facts both have this food with about the same nutrition.
    public var isConfirmed: Bool
    public var id: String { food.id }
}

extension FoodQuery {
    /// Puts both databases' answers in one list. Foods both agree on come first, if
    /// they are what was typed: "banana" doesn't mean banana chips, agreed or not;
    /// the rest are in order of how closely they fit what was typed. Every entry
    /// keeps the numbers of the one database it came from: nothing is blended.
    public func combine(usda: [FoodItem], openFoodFacts: [FoodItem], limit: Int = 25) -> [FoodMatch] {
        // Taking turns, so neither database gains from being listed first.
        var both: [FoodItem] = []
        for i in 0..<max(usda.count, openFoodFacts.count) {
            if i < usda.count { both.append(usda[i]) }
            if i < openFoodFacts.count { both.append(openFoodFacts[i]) }
        }
        let fits = scored(both)
        let exact = fits.map(\.food).filter { coverage($0) == 1 }
        let ordered = fits.map { food, score -> (food: FoodItem, score: Double) in
            // Entries whose numbers stand alone are often typing mistakes.
            let others = exact.filter { $0.id != food.id }
            let backing = others.isEmpty ? 0 : Double(others.filter { Self.sameNutrition(food, $0) }.count) / Double(others.count)
            return (food, score + backing * 0.2 - min(0.3, Double(extraWords(food)) * 0.06))
        }
        .sorted { $0.score > $1.score }
        .map(\.food)

        var confirmed: [FoodItem] = []
        var partners = Set<String>()
        for f in ordered where coverage(f) == 1 && extraWords(f) < words.count && !partners.contains(f.id) {
            // One entry stands for each food they agree on.
            if confirmed.contains(where: { Self.sameNutrition($0, f) && Self.sameFood($0, f) }) { continue }
            guard let twin = exact.first(where: { $0.source != f.source && Self.sameNutrition($0, f) && Self.sameFood($0, f) }) else { continue }
            confirmed.append(f)
            partners.insert(twin.id)
        }
        let top = Set(confirmed.map(\.id))
        let rest = ordered.filter { !top.contains($0.id) && !partners.contains($0.id) }
        return Array((confirmed.map { FoodMatch(food: $0, isConfirmed: true) } + rest.map { FoodMatch(food: $0, isConfirmed: false) }).prefix(limit))
    }

    /// Words in the name that weren't typed and could make it a different food.
    func extraWords(_ f: FoodItem) -> Int {
        let plain: Set<String> = ["raw", "fresh", "ripe", "plain", "whole", "organic", "natural", "original", "boneless", "skinless", "uncooked", "nf", "ns"]
        return Self.nameWords(f.name).subtracting(Self.nameWords(terms)).subtracting(Self.nameWords(f.brand ?? "")).subtracting(plain).count
    }

    /// Calories and macros about the same, allowing for rounding on labels.
    static func sameNutrition(_ a: FoodItem, _ b: FoodItem) -> Bool {
        let x: Nutrients, y: Nutrients
        if a.unit == .serving || b.unit == .serving {
            guard let p = a.perServing, let q = b.perServing else { return false }
            (x, y) = (p, q)
        } else {
            (x, y) = (a.nutrients(amount: 100), b.nutrients(amount: 100))
        }
        func near(_ p: Double, _ q: Double, _ least: Double) -> Bool { abs(p - q) <= max(least, max(p, q) * 0.15) }
        return near(x.kcal, y.kcal, 8) && near(x.protein, y.protein, 1.5) && near(x.carbs, y.carbs, 1.5) && near(x.fat, y.fat, 1.5)
    }

    /// Names that say the same thing, and not two different brands.
    static func sameFood(_ a: FoodItem, _ b: FoodItem) -> Bool {
        let p = nameWords(a.brand ?? ""), q = nameWords(b.brand ?? "")
        if !p.isEmpty, !q.isEmpty, p.isDisjoint(with: q) { return false }
        let brands = p.union(q)
        func own(_ f: FoodItem) -> Set<String> {
            let all = nameWords(f.name), rest = all.subtracting(brands)
            return rest.isEmpty ? all : rest
        }
        let x = own(a), y = own(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count)) >= 0.75
    }

    private static func nameWords(_ s: String) -> Set<String> {
        let skip: Set<String> = ["and", "with", "the", "of", "in", "inc", "llc", "co", "company", "foods"]
        return Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 && !skip.contains($0) }.map {
            // "breasts" and "breast" are the same word.
            $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0
        })
    }
}
