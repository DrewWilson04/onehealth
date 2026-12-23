import Foundation

/// A food as it was logged, put back together from its separate nutrient samples.
public struct LoggedFood: Sendable, Hashable, Identifiable {
    /// ID of the calorie sample.
    public var id: String
    /// Nil when the app that logged it didn't save a name.
    public var name: String?
    public var date: Date
    public var meal: MealSlot
    public var nutrients: Nutrients
    public var source: SourceRef
    /// Every sample that belongs to this food, for deleting it.
    public var parts: [MetricID: String]
}

public enum FoodDay {
    /// Everything one food can be made of. Calories come first.
    public static let metrics: [MetricID] = [.dietaryEnergy, .protein, .carbohydrates, .fat, .fiber, .sugar, .sodium]
    public static let nameKey = "HKFoodType"
    public static let mealKey = "PulseBoardMeal"

    /// Foods in the order they were eaten. Apple Health stores each nutrient on
    /// its own, so parts are matched by time, app and food name. Two of the
    /// same food logged at once stay two foods.
    public static func foods(_ samples: [MetricID: [Sample]], calendar: Calendar) -> [LoggedFood] {
        struct Key: Hashable { var start: Date; var source: String; var name: String? }
        func key(_ s: Sample) -> Key { Key(start: s.start, source: s.source.key, name: s.metadata?[nameKey]) }

        var pool: [MetricID: [Key: [Sample]]] = [:]
        for id in metrics.dropFirst() { pool[id] = Dictionary(grouping: samples[id] ?? [], by: key) }

        return (samples[.dietaryEnergy] ?? []).sorted { ($0.start, $0.id) < ($1.start, $1.id) }.map { e in
            let k = key(e)
            var parts: [MetricID: String] = [.dietaryEnergy: e.id]
            func take(_ id: MetricID) -> Double? {
                guard var left = pool[id]?[k], !left.isEmpty else { return nil }
                let s = left.removeFirst()
                pool[id]?[k] = left
                parts[id] = s.id
                return s.value
            }
            let n = Nutrients(kcal: e.value, protein: take(.protein) ?? 0, carbs: take(.carbohydrates) ?? 0, fat: take(.fat) ?? 0,
                              fiber: take(.fiber), sugar: take(.sugar), sodium: take(.sodium))
            let meal = e.metadata?[mealKey].flatMap(MealSlot.init(rawValue:)) ?? .usual(hour: calendar.component(.hour, from: e.start))
            return LoggedFood(id: e.id, name: e.metadata?[nameKey].flatMap { $0.isEmpty ? nil : $0 }, date: e.start, meal: meal,
                              nutrients: n, source: e.source, parts: parts)
        }
    }
}

extension MealSlot {
    /// The meal people usually have at this hour (0 to 23).
    public static func usual(hour: Int) -> MealSlot {
        switch hour {
        case 4..<11: return .breakfast
        case 11..<15: return .lunch
        case 17..<22: return .dinner
        default: return .snack
        }
    }
}
