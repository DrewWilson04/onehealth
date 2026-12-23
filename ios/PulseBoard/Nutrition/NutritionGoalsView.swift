import SwiftUI
import PulseCore
import PulseKit

/// Daily calories, macros and water. They're saved with the user's other
/// goals, so they also show under Challenges with a streak.
struct NutritionGoalsView: View {
    var isSheet = false
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var values: [MetricID: Double] = [:]
    @State private var direction = GoalDirection.atLeast
    @State private var started = false
    /// Average calories burned a day, from Apple Health.
    @State private var burned: Double?

    private var units: UnitPrefs { UnitPrefs(settings.preferences) }

    var body: some View {
        Form {
            Section {
                field("Calories", .dietaryEnergy, "kcal")
                Picker("Calorie goal", selection: $direction) {
                    Text("Reach it").tag(GoalDirection.atLeast)
                    Text("Stay under it").tag(GoalDirection.atMost)
                }
                .pickerStyle(.segmented)
            } footer: {
                if let burned { Text("You burned about \(NutritionFormat.kcal(burned)) kcal a day over the last two weeks, according to Apple Health.") }
            }
            Section {
                ForEach(Macro.allCases) { field($0.title, $0.metric, "g") }
            } footer: {
                if let k = macroKcal { Text("These add up to about \(NutritionFormat.kcal(k)) kcal.") }
            }
            Section {
                field("Water", .water, units.volumeUnit)
            } footer: {
                Text("Leave anything empty to skip it. These are your own goals, not medical advice.")
            }
        }
        .navigationTitle("Food goals")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheet { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
        }
        .onAppear(perform: start)
        .task { burned = await averageBurned() }
    }

    private func field(_ title: String, _ id: MetricID, _ unit: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                NumberField(title, value: Binding(get: { values[id] }, set: { values[id] = $0 })).frame(maxWidth: 110)
                Text(unit).foregroundStyle(Midnight.secondary)
            }
        }
    }

    private var macroKcal: Double? {
        guard let p = values[.protein], let c = values[.carbohydrates], let f = values[.fat] else { return nil }
        return p * 4 + c * 4 + f * 9
    }

    private static let edited: [MetricID] = [.dietaryEnergy, .protein, .carbohydrates, .fat, .water]

    private func start() {
        guard !started else { return }
        started = true
        for id in Self.edited {
            guard let t = services.nutritionGoal(id)?.target else { continue }
            values[id] = id == .water ? (t / units.toML(1)).rounded() : t
        }
        direction = services.nutritionGoal(.dietaryEnergy)?.direction ?? .atLeast
    }

    private func save() {
        for id in Self.edited {
            let old = services.nutritionGoal(id)
            guard let v = values[id], v > 0 else {
                if let old { settings.deleteGoal(old.id) }
                continue
            }
            var g = old ?? Goal(id: "nutrition.\(id.rawValue)", metric: id, target: v)
            // Unchanged water isn't rewritten, so 2 L doesn't drift to 2.01 L.
            if id == .water { if (g.target / units.toML(1)).rounded() != v || old == nil { g.target = units.toML(v) } } else { g.target = v }
            if id == .dietaryEnergy { g.direction = direction }
            if g != old { settings.saveGoal(g) }
        }
        dismiss()
    }

    /// Resting plus active calories. Nil without a week of full days.
    private func averageBurned() async -> Double? {
        let today = DayKey.today(services.calendar)
        func rows(_ id: MetricID) async -> [DayKey: Double] {
            let r = (try? await services.store.aggregates(id, period: .day, from: today.addingDays(-14), to: today.addingDays(-1))) ?? []
            return Dictionary(r.compactMap { a in a.sum.map { (a.day, $0) } }, uniquingKeysWith: { a, _ in a })
        }
        let resting = await rows(.basalEnergy), active = await rows(.activeEnergy)
        let days = resting.compactMap { d, r -> Double? in r > 500 ? r + (active[d] ?? 0) : nil }
        return days.count >= 7 ? days.reduce(0, +) / Double(days.count) : nil
    }
}
