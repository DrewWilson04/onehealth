import SwiftUI
import PulseCore
import PulseKit

/// Saves a new weight to Apple Health.
struct WeightEditor: View {
    let currentKg: Double?
    var onSaved: (Double) -> Void
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double?
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        let units = UnitPrefs(settings.preferences)
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    NumberField("Weight", value: $value, decimal: true, alignment: .leading).font(Midnight.display(40))
                    Text(units.weightUnit).font(.title3).foregroundStyle(Midnight.secondary)
                }
                .padding(18)
                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(error ?? "Saved to Apple Health as today's weight. Earlier entries stay in your history.")
                    .font(.footnote).foregroundStyle(error == nil ? Midnight.secondary : Midnight.declining)
                Spacer()
            }
            .padding(20)
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "Saving…" : "Save") { save(units) }.disabled((value ?? 0) <= 0 || saving) }
            }
        }
        .onAppear { if value == nil { value = currentKg.map { $0 / UnitPrefs(settings.preferences).toKg(1) } } }
    }

    private func save(_ units: UnitPrefs) {
        guard let value else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await services.logWeight(kg: units.toKg(value))
                onSaved(units.toKg(value))
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

/// Birthday, for age and heart rate zones. Apps can't change the one in Apple
/// Health, so this one is kept on the device.
struct BirthdayEditor: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var date = Calendar.current.date(byAdding: .year, value: -30, to: Date()) ?? Date()

    /// Whole years. Reads `profile` so views update when the birthday changes.
    static func age(_ services: AppServices, _ profile: Profile) -> Int? {
        _ = profile.birthday
        return services.provider.age().map { Int($0) }
    }

    private var range: ClosedRange<Date> {
        let cal = Calendar.current, now = Date()
        return (cal.date(byAdding: .year, value: -110, to: now) ?? .distantPast)...(cal.date(byAdding: .year, value: -13, to: now) ?? now)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                DatePicker("Birthday", selection: $date, in: range, displayedComponents: .date)
                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                Text("Your age sets your heart rate zones, so your scores will be worked out again. It's kept on this device. Apps can't change the birthday in Apple Health.")
                    .font(.footnote).foregroundStyle(Midnight.secondary)
                if Profile.shared.birthday != nil, services.provider.healthDateOfBirth() != nil {
                    Button("Use the birthday in Apple Health") { save(nil) }.buttonStyle(PillButtonStyle())
                }
                Spacer()
            }
            .padding(20)
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Birthday")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(DayKey(date, calendar: .current)) } }
            }
        }
        .onAppear {
            if let c = services.provider.dateOfBirth(), let d = Calendar.current.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) {
                date = min(max(d, range.lowerBound), range.upperBound)
            }
        }
    }

    private func save(_ b: DayKey?) {
        // Recomputing scores can take a moment; no need to wait for it.
        Task { await services.setBirthday(b) }
        dismiss()
    }
}
