import SwiftUI
import Charts
import PulseCore
import PulseKit

/// One day of food and drink: totals against goals, the last week, and every
/// entry by meal.
struct NutritionView: View {
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(IngestionStatus.self) private var status
    @State private var model = NutritionModel()
    @State private var daysAgo = 0
    @State private var adding: Adding?
    @State private var editingGoals = false
    @State private var deleting: Entry?
    @State private var error: String?

    private enum Adding: String, Identifiable { case search, scan; var id: String { rawValue } }

    /// A food or a drink of water.
    private enum Entry: Identifiable {
        case food(LoggedFood), water(Sample)
        var id: String {
            switch self {
            case .food(let f): return f.id
            case .water(let s): return s.id
            }
        }
    }

    private var units: UnitPrefs { UnitPrefs(settings.preferences) }
    private var day: DayKey { DayKey.today(services.calendar).addingDays(-daysAgo) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    dayPicker
                    MidnightCard(padding: 18) {
                        VStack(alignment: .leading, spacing: 16) {
                            NutritionSummaryRows(model: model)
                            Divider().overlay(Midnight.divider)
                            WaterRow(ml: model.total(.water), canAdd: daysAgo == 0)
                            if let s = extras { Text(s).font(.footnote).foregroundStyle(Midnight.secondary) }
                        }
                    }
                    Button("Edit goals") { editingGoals = true }.buttonStyle(PillButtonStyle())
                }
                if daysAgo == 0 { add }
                entries
                if model.week.contains(where: { $0.kcal > 0 }) { week }
                Text("Totals come from Apple Health, so food logged in your other apps counts too. Database numbers can be wrong, and this isn't medical advice.")
                    .font(.caption).foregroundStyle(Midnight.tertiary)
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(Midnight.background.ignoresSafeArea())
        .navigationTitle("Food and drink")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: "\(day)-\(status.dataRevision)") { await model.load(services: services, day: day, detail: true) }
        .sheet(item: $adding) { a in FoodSearchView(start: a == .scan ? .scan : .search("")) { adding = nil } }
        .sheet(isPresented: $editingGoals) { NavigationStack { NutritionGoalsView(isSheet: true) } }
        .confirmationDialog("Delete this entry?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { e in
            Button("Delete", role: .destructive) { delete(e) }
        } message: { _ in Text("It's removed from Apple Health too.") }
        .alert("Couldn't delete", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private var dayPicker: some View {
        HStack {
            Button { daysAgo += 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("Day before")
            Spacer()
            Text(GymFormat.when(day.date(services.calendar), calendar: services.calendar)).font(Midnight.display(20)).foregroundStyle(Midnight.text)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { daysAgo -= 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(daysAgo == 0)
                .accessibilityLabel("Day after")
        }
        .font(.headline)
    }

    private var extras: String? {
        var out: [String] = []
        if model.total(.fiber) > 0 { out.append("Fiber \(FoodFormat.grams(model.total(.fiber)))") }
        if model.total(.sugar) > 0 { out.append("Sugar \(FoodFormat.grams(model.total(.sugar)))") }
        if model.total(.sodium) > 0 { out.append("Sodium \(NutritionFormat.kcal(model.total(.sodium))) mg") }
        return out.isEmpty ? nil : out.joined(separator: " · ")
    }

    private var add: some View {
        HStack(spacing: 10) {
            Button("Add food") { adding = .search }.buttonStyle(PrimaryButtonStyle())
            Button { adding = .scan } label: {
                Image(systemName: "barcode.viewfinder").font(.title2).foregroundStyle(Midnight.accent)
                    .frame(width: 52, height: 52)
                    .background(Midnight.card, in: Circle())
                    .overlay(Circle().strokeBorder(Midnight.cardBorder, lineWidth: 1))
            }
            .accessibilityLabel("Scan a barcode")
        }
    }

    // MARK: Entries

    @ViewBuilder private var entries: some View {
        if model.loaded && model.foods.isEmpty && model.drinks.isEmpty {
            Text(daysAgo == 0 ? "Nothing logged yet today." : "Nothing was logged this day.").font(.subheadline).foregroundStyle(Midnight.secondary)
        }
        ForEach(MealSlot.allCases) { slot in
            let foods = model.foods.filter { $0.meal == slot }
            if !foods.isEmpty {
                group(slot.title, "\(NutritionFormat.kcal(foods.reduce(0) { $0 + $1.nutrients.kcal })) kcal", foods.map { Entry.food($0) })
            }
        }
        if !model.drinks.isEmpty {
            group("Water", NutritionFormat.water(model.total(.water), goal: nil, units: units), model.drinks.map { Entry.water($0) })
        }
    }

    private func group(_ title: String, _ total: String, _ entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title) { Text(total).font(.subheadline.weight(.bold)).foregroundStyle(Midnight.secondary) }
            MidnightCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(entries) { e in
                        if e.id != entries.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                        row(e)
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ e: Entry) -> some View {
        switch e {
        case .food(let f):
            let n = f.nutrients
            line(e, f.name ?? "Food", "\(FoodFormat.grams(n.protein)) protein · \(FoodFormat.grams(n.carbs)) carbs · \(FoodFormat.grams(n.fat)) fat",
                 value: "\(NutritionFormat.kcal(n.kcal)) kcal", source: f.source)
        case .water(let s):
            line(e, "Water", s.start.formatted(date: .omitted, time: .shortened), value: NutritionFormat.water(s.value, goal: nil, units: units), source: s.source)
        }
    }

    private func line(_ e: Entry, _ title: String, _ detail: String, value: String, source: SourceRef) -> some View {
        // Apple Health only lets an app delete what it saved itself.
        let ours = source.bundleId == Bundle.main.bundleIdentifier
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                Text(detail).font(.footnote).foregroundStyle(Midnight.secondary)
                if !ours { Text("From \(source.name)").font(.footnote).foregroundStyle(Midnight.tertiary) }
            }
            Spacer(minLength: 6)
            Text(value).font(.subheadline.weight(.bold)).foregroundStyle(Midnight.text).fixedSize()
            if ours {
                Button { deleting = e } label: { Image(systemName: "trash").font(.footnote).foregroundStyle(Midnight.tertiary).frame(width: 36, height: 44) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete \(title)")
            }
        }
        .padding(.leading, 16).padding(.trailing, ours ? 6 : 16).padding(.vertical, 10)
    }

    private func delete(_ e: Entry) {
        Task {
            do {
                switch e {
                case .food(let f): try await services.deleteFood(f)
                case .water(let s):
                    try await services.writer.delete(id: s.id, metric: .water)
                    await services.didWrite([.water])
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    // MARK: Week

    private var week: some View {
        let logged = model.week.filter { $0.kcal > 0 }
        let average = logged.reduce(0) { $0 + $1.kcal } / Double(max(1, logged.count))
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(daysAgo == 0 ? "Last 7 days" : "7 days up to this one", subtitle: "\(NutritionFormat.kcal(average)) kcal on an average logged day")
            MidnightCard {
                Chart {
                    ForEach(model.week) { b in
                        BarMark(x: .value("Day", b.day.date(services.calendar), unit: .day), y: .value("Calories", b.kcal))
                            .foregroundStyle(b.day == day ? NutritionFormat.color : NutritionFormat.color.opacity(0.45))
                            .cornerRadius(5)
                    }
                    if let g = services.nutritionGoal(.dietaryEnergy)?.target {
                        RuleMark(y: .value("Goal", g)).foregroundStyle(Midnight.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) } }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Midnight.divider)
                    AxisValueLabel()
                } }
                .frame(height: 150)
                .accessibilityLabel("Calories eaten each day")
            }
        }
    }
}
