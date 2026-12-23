import SwiftUI
import PulseCore
import PulseKit

/// Today's "Food and drink": calories, macros and water against the user's
/// goals. Tapping it opens the full day.
struct NutritionSection: View {
    @Environment(AppServices.self) private var services
    @Environment(IngestionStatus.self) private var status
    @State private var model = NutritionModel()
    @State private var adding = false

    var body: some View {
        let today = DayKey.today(services.calendar)
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Food and drink") {
                Button("Add food") { adding = true }.font(.subheadline.weight(.semibold))
            }
            MidnightCard(padding: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    NavigationLink { NutritionView() } label: { NutritionSummaryRows(model: model).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                    Divider().overlay(Midnight.divider)
                    WaterRow(ml: model.total(.water), canAdd: true)
                }
            }
        }
        .loadWhenActive("\(today)-\(status.dataRevision)") { await model.load(services: services, day: today) }
        .sheet(isPresented: $adding) { FoodSearchView(start: .search("")) { adding = false } }
    }
}

/// Calorie ring next to protein, carbs and fat.
struct NutritionSummaryRows: View {
    let model: NutritionModel
    @Environment(AppServices.self) private var services

    var body: some View {
        let eaten = model.total(.dietaryEnergy)
        let goal = services.nutritionGoal(.dietaryEnergy)
        let over = goal.map { $0.direction == .atMost && eaten > $0.target } ?? false
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 20) {
                ZStack {
                    ScoreRing(progress: goal.map { $0.target > 0 ? eaten / $0.target : 0 } ?? 0, 
                              color: over ? Midnight.declining : NutritionFormat.color, lineWidth: 11)
                    VStack(spacing: 1) {
                        Text(NutritionFormat.kcal(eaten)).font(Midnight.display(26)).tracking(-0.5).foregroundStyle(Midnight.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(goal.map { "of \(NutritionFormat.kcal($0.target))" } ?? "kcal").font(.caption).foregroundStyle(Midnight.secondary)
                    }
                    .padding(.horizontal, 16)
                }
                .frame(width: 118, height: 118)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Calories eaten")
                .accessibilityValue("\(NutritionFormat.kcal(eaten))" + (goal.map { " of \(NutritionFormat.kcal($0.target))" } ?? ""))
                VStack(spacing: 12) { ForEach(Macro.allCases) { macro($0) } }
            }
            if let s = NutritionFormat.left(eaten, goal: goal) {
                Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
            } else {
                Text("Set goals to see how much you have left.").font(.footnote).foregroundStyle(Midnight.secondary)
            }
        }
    }

    private func macro(_ m: Macro) -> some View {
        let v = model.total(m.metric)
        let goal = services.nutritionGoal(m.metric)?.target
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(m.title).font(.footnote).foregroundStyle(Midnight.secondary)
                Spacer(minLength: 6)
                Text(goal.map { "\(Int(v.rounded())) of \(Int($0.rounded())) g" } ?? "\(Int(v.rounded())) g")
                    .font(.footnote.weight(.bold)).foregroundStyle(Midnight.text).lineLimit(1)
            }
            ProgressBar(progress: goal.map { $0 > 0 ? v / $0 : 0 } ?? 0, color: m.color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Water for the day, with a one-tap glass.
struct WaterRow: View {
    let ml: Double
    let canAdd: Bool
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        let units = UnitPrefs(settings.preferences)
        let glass: Double = units.imperial ? 8 : 250
        let goal = services.nutritionGoal(.water)?.target
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Water", systemImage: "drop.fill").font(.footnote).foregroundStyle(Midnight.secondary)
                    Spacer(minLength: 6)
                    Text(NutritionFormat.water(ml, goal: goal, units: units)).font(.footnote.weight(.bold)).foregroundStyle(Midnight.text).lineLimit(1)
                }
                ProgressBar(progress: goal.map { $0 > 0 ? ml / $0 : 0 } ?? 0, color: Midnight.rem)
            }
            .accessibilityElement(children: .combine)
            if canAdd {
                Button("+ \(Int(glass)) \(units.volumeUnit)") { add(units.toML(glass)) }
                    .buttonStyle(PillButtonStyle())
                    .disabled(saving)
                    .fixedSize()
                    .accessibilityLabel("Add \(Int(glass)) \(units.imperial ? "fluid ounces" : "milliliters") of water")
            }
        }
        .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private func add(_ ml: Double) {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await services.writer.log(.water, value: ml, at: Date())
                await services.didWrite([.water])
            } catch { self.error = error.localizedDescription }
        }
    }
}
