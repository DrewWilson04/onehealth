import SwiftUI
import PulseCore
import PulseKit

/// Find a food by name or barcode, check the amount and save it.
struct FoodSearchView: View {
    enum Start: Hashable { case search(String), scan }

    let start: Start
    /// Called after something was saved.
    var onSaved: () -> Void

    private enum Step: Hashable { case scan, typeIn, portion(FoodItem, String) }

    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var text = ""
    /// The text the results are for.
    @State private var searched = ""
    @State private var results: [FoodMatch] = []
    @State private var searching = false
    @State private var message: String?
    @State private var started = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        TextField("Food or brand", text: $text)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .onSubmit { search() }
                            .padding(.horizontal, 16).frame(minHeight: 50)
                            .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Button { path.append(.scan) } label: {
                            Image(systemName: "barcode.viewfinder").font(.title2).foregroundStyle(Midnight.accent)
                                .frame(width: 50, height: 50)
                                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .accessibilityLabel("Scan a barcode")
                    }
                    if text != searched, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button("Find food") { search() }.buttonStyle(PrimaryButtonStyle()).disabled(searching)
                    }
                    if searching { ProgressView("Looking it up…").frame(maxWidth: .infinity).padding(.vertical, 24) }
                    if let message { Text(message).font(.subheadline).foregroundStyle(Midnight.secondary) }
                    if !results.isEmpty, text == searched { list }
                    Button("Type it in yourself") { path.append(.typeIn) }.buttonStyle(PillButtonStyle())
                    FoodCredits()
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Find food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .scan: BarcodeScanView { path.append(.portion($0, "")) } onTypeIn: { path.append(.typeIn) }
                case .typeIn: FoodLogView(name: FoodQuery(text).terms) { onSaved() }
                case .portion(let f, let typed): FoodPortionView(food: f, query: FoodQuery(typed)) { dismiss(); onSaved() }
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            switch start {
            case .search(let t):
                text = t
                if !t.isEmpty { search() }
            case .scan: path = [.scan]
            }
        }
    }

    private var list: some View {
        let q = FoodQuery(searched)
        return VStack(spacing: 0) {
            ForEach(results) { m in
                if m.id != results.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                Button { path.append(.portion(m.food, searched)) } label: { FoodRow(match: m, query: q) }.buttonStyle(.plain)
            }
        }
        .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func search() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !searching else { return }
        searching = true
        message = nil
        results = []
        Task {
            defer { searching = false }
            do {
                let found = try await FoodLookup.shared.search(t)
                results = found.matches
                searched = text
                message = found.note
                if results.isEmpty { message = "Nothing found for “\(t)”. Try fewer words, or the brand name." }
            } catch { message = error.localizedDescription }
        }
    }
}

/// One food in a list, with the amount that was typed and who vouches for it.
struct FoodRow: View {
    let match: FoodMatch
    let query: FoodQuery

    var body: some View {
        let food = match.food
        let amount = query.portion(of: food)
        let n = food.nutrients(amount: amount)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(food.name).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text).multilineTextAlignment(.leading)
                if let b = food.brand { Text(b).font(.footnote).foregroundStyle(Midnight.secondary) }
                Text(FoodFormat.amount(amount, of: food)).font(.footnote).foregroundStyle(Midnight.secondary)
                if match.isConfirmed {
                    Label("Both databases agree", systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold)).foregroundStyle(Midnight.accent)
                } else {
                    Text(food.source == .usda ? "USDA" : "Open Food Facts").font(.caption).foregroundStyle(Midnight.tertiary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(Int(n.kcal.rounded())) kcal").font(.subheadline.weight(.bold)).foregroundStyle(Midnight.text)
                Text("\(FoodFormat.grams(n.protein)) protein").font(.footnote).foregroundStyle(Midnight.secondary)
            }
        }
        .padding(16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

enum FoodFormat {
    static func grams(_ v: Double) -> String { "\(v.formatted(.number.precision(.fractionLength(0...(v < 10 ? 1 : 0))))) g" }

    /// "1 bottle (340 ml)", "2 servings", "170 g".
    static func amount(_ a: Double, of f: FoodItem) -> String {
        let unit = f.unit == .milliliter ? "ml" : "g"
        guard let one = f.servingAmount, one > 0 else { return "\(Int(a.rounded())) \(unit)" }
        let n = a / one
        // Labels often include the weight already: "1 bottle (340 ml)", "340g".
        let hasWeight = f.unit == .serving || f.servingText?.range(of: #"\d\s*(g|ml)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        if abs(n - 1) < 0.001 { return (f.servingText ?? "1 serving") + (hasWeight ? "" : " (\(Int(one.rounded())) \(unit))") }
        if f.unit == .serving || abs(n * 2 - (n * 2).rounded()) < 0.001 {
            return "\(n.formatted(.number.precision(.fractionLength(0...1)))) servings" + (f.unit == .serving ? "" : " (\(Int(a.rounded())) \(unit))")
        }
        return "\(Int(a.rounded())) \(unit)"
    }
}

/// How much of it, which meal, and save.
struct FoodPortionView: View {
    let food: FoodItem
    var onSaved: () -> Void
    @Environment(AppServices.self) private var services
    @State private var amount: Double
    @State private var typedAmount: Double?
    @State private var meal = MealSlot.defaultForNow
    @State private var date = Date()
    @State private var saving = false
    @State private var error: String?

    init(food: FoodItem, query: FoodQuery, onSaved: @escaping () -> Void) {
        self.food = food
        self.onSaved = onSaved
        let a = query.portion(of: food)
        _amount = State(initialValue: a)
        _typedAmount = State(initialValue: a.rounded())
    }

    private var unit: String { food.unit == .milliliter ? "ml" : "g" }

    var body: some View {
        let n = food.nutrients(amount: amount)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name).font(Midnight.display(24)).foregroundStyle(Midnight.text)
                    if let b = food.brand { Text(b).font(.subheadline).foregroundStyle(Midnight.secondary) }
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int(n.kcal.rounded()))").font(Midnight.display(44)).foregroundStyle(Midnight.text)
                        Text("kcal").font(.headline).foregroundStyle(Midnight.secondary)
                    }
                    HStack {
                        macro("Protein", n.protein, Midnight.strain)
                        macro("Carbs", n.carbs, Midnight.energy)
                        macro("Fat", n.fat, Midnight.calories)
                    }
                    let more = [n.fiber.map { "Fiber \(FoodFormat.grams($0))" }, n.sugar.map { "Sugar \(FoodFormat.grams($0))" },
                                n.sodium.map { "Sodium \(Int($0.rounded())) mg" }].compactMap { $0 }
                    if !more.isEmpty { Text(more.joined(separator: " · ")).font(.footnote).foregroundStyle(Midnight.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                VStack(spacing: 0) {
                    if let one = food.servingAmount, one > 0 {
                        Stepper(FoodFormat.amount(amount, of: food)) { set(amount + one / 2) } onDecrement: { set(max(one / 2, amount - one / 2)) }
                            .frame(minHeight: 54)
                        if food.unit != .serving { Divider().overlay(Midnight.divider) }
                    }
                    if food.unit != .serving {
                        HStack {
                            Text("Amount")
                            Spacer()
                            NumberField("Amount in \(unit)", value: Binding(get: { typedAmount }, set: { typedAmount = $0; amount = $0 ?? 0 })).frame(maxWidth: 100)
                            Text(unit).foregroundStyle(Midnight.secondary)
                        }
                        .frame(minHeight: 54)
                    }
                    Divider().overlay(Midnight.divider)
                    HStack {
                        Text("Meal")
                        Spacer()
                        Picker("Meal", selection: $meal) { ForEach(MealSlot.allCases) { Text($0.title).tag($0) } }
                    }
                    .frame(minHeight: 54)
                    Divider().overlay(Midnight.divider)
                    DatePicker("When", selection: $date, in: ...Date()).frame(minHeight: 54)
                }
                .padding(.horizontal, 16)
                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text(food.source == .usda ? "From USDA FoodData Central" : "From Open Food Facts, entered by volunteers. Check it against the label.")
                    .font(.caption).foregroundStyle(Midnight.tertiary)
            }
            .foregroundStyle(Midnight.text)
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Midnight.sheet.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            Button(saving ? "Saving…" : "Save", action: save).buttonStyle(PrimaryButtonStyle())
                .disabled(saving || amount <= 0).opacity(amount <= 0 ? 0.4 : 1).pinnedBar(Midnight.sheet)
        }
        .navigationTitle("How much?")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private func set(_ a: Double) {
        amount = a
        typedAmount = a.rounded()
    }

    private func macro(_ name: String, _ v: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(FoodFormat.grams(v)).font(.headline).foregroundStyle(color)
            Text(name).font(.caption).foregroundStyle(Midnight.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func save() {
        saving = true
        let n = food.nutrients(amount: amount)
        let entry = FoodEntry(name: food.fullName, date: date, kcal: n.kcal, protein: n.protein, carbs: n.carbs, fat: n.fat,
                              fiber: n.fiber, sugar: n.sugar, sodium: n.sodium, meal: meal)
        Task {
            defer { saving = false }
            do {
                let id = try await services.writer.logFood(entry)
                try? await services.store.addFoodLog(entry, healthKitId: id)
                await services.didWrite([.dietaryEnergy, .protein, .carbohydrates, .fat])
                onSaved()
            } catch { self.error = error.localizedDescription }
        }
    }
}
