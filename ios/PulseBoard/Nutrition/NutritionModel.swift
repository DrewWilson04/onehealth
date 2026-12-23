import SwiftUI
import Observation
import PulseCore
import PulseKit

/// One day of eating and drinking, read from the local copy of Apple Health.
@MainActor
@Observable
final class NutritionModel {
    struct Bar: Identifiable {
        var day: DayKey
        var kcal: Double
        var id: DayKey { day }
    }

    private(set) var totals: [MetricID: Double] = [:]
    private(set) var foods: [LoggedFood] = []
    private(set) var drinks: [Sample] = []
    /// Calories for the seven days ending on the day shown.
    private(set) var week: [Bar] = []
    private(set) var loaded = false

    func total(_ id: MetricID) -> Double { totals[id] ?? 0 }

    func load(services: AppServices, day: DayKey, detail: Bool = false) async {
        let cal = services.calendar
        var sums: [MetricID: Double] = [:]
        for id in FoodDay.metrics + [.water] {
            sums[id] = (try? await services.store.aggregates(id, period: .day, from: day, to: day))?.first?.sum
        }
        var samples: [MetricID: [Sample]] = [:]
        var water: [Sample] = []
        var bars: [Bar] = []
        if detail {
            let from = day.date(cal), to = day.addingDays(1).date(cal)
            for id in FoodDay.metrics {
                samples[id] = ((try? await services.store.samples(id, from: from, to: to)) ?? []).filter { $0.start >= from }
            }
            water = ((try? await services.store.samples(.water, from: from, to: to)) ?? []).filter { $0.start >= from }
            let rows = (try? await services.store.aggregates(.dietaryEnergy, period: .day, from: day.addingDays(-6), to: day)) ?? []
            bars = DayKey.range(day.addingDays(-6), through: day).map { d in Bar(day: d, kcal: rows.first { $0.day == d }?.sum ?? 0) }
        }
        guard !Task.isCancelled else { return }
        totals = sums
        foods = FoodDay.foods(samples, calendar: cal)
        drinks = water
        week = bars
        loaded = true
    }
}

/// The nutrients people set goals for, with their color.
enum Macro: CaseIterable, Identifiable {
    case protein, carbs, fat
    var id: Self { self }
    var metric: MetricID {
        switch self {
        case .protein: return .protein
        case .carbs: return .carbohydrates
        case .fat: return .fat
        }
    }
    var title: String {
        switch self {
        case .protein: return "Protein"
        case .carbs: return "Carbs"
        case .fat: return "Fat"
        }
    }
    var color: Color {
        switch self {
        case .protein: return Midnight.strain
        case .carbs: return Midnight.energy
        case .fat: return Midnight.calories
        }
    }
}

enum NutritionFormat {
    static let color = Midnight.improving

    static func kcal(_ v: Double) -> String { Int(v.rounded()).formatted() }

    /// "750 kcal left", "120 kcal over", or nil without a goal.
    static func left(_ eaten: Double, goal: Goal?) -> String? {
        guard let g = goal, g.target > 0 else { return nil }
        let d = (g.target - eaten).rounded()
        if d > 0 { return "\(kcal(d)) kcal left" }
        if d == 0 { return "Right on your goal" }
        return g.direction == .atMost ? "\(kcal(-d)) kcal over" : "Goal reached"
    }

    /// Water in the user's unit: "40 of 64 fl oz".
    static func water(_ ml: Double, goal: Double?, units: UnitPrefs) -> String {
        func v(_ ml: Double) -> String { Int((ml / units.toML(1)).rounded()).formatted() }
        return goal.map { "\(v(ml)) of \(v($0)) \(units.volumeUnit)" } ?? "\(v(ml)) \(units.volumeUnit)"
    }
}
