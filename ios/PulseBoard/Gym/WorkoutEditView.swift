import SwiftUI
import PulseCore
import PulseKit

/// Edit a workout, or add what another app didn't record.
struct WorkoutEditView: View {
    private let original: GymWorkout
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GymWorkout
    @State private var exercises: [GymExercise]
    @State private var minutes: Double?
    @State private var notes: String
    @State private var newText = ""
    @State private var notRead: String?
    @State private var saving = false

    init(workout: GymWorkout) {
        original = workout
        _draft = State(initialValue: workout)
        _exercises = State(initialValue: workout.exercises.filter { !Self.isPlaceholder($0, workout) })
        _minutes = State(initialValue: workout.durationMinutes.map { $0.rounded() })
        _notes = State(initialValue: workout.notes ?? "")
    }

    private var units: UnitPrefs { UnitPrefs(settings.preferences) }
    private var elsewhere: Bool { original.recordedElsewhere == true }

    /// "Strength Training, 52 min" stands in for a workout with no exercises yet.
    private static func isPlaceholder(_ e: GymExercise, _ w: GymWorkout) -> Bool {
        w.recordedElsewhere == true && e.isCardio && e.muscles.isEmpty && e.distanceMeters == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    if !elsewhere {
                        DatePicker("Started", selection: $draft.date, in: ...Date())
                        LabeledContent("Minutes") { NumberField("Minutes", value: $minutes) }
                    }
                } footer: {
                    if elsewhere { Text("The time and length come from \(original.sourceName ?? "Apple Health").") }
                }

                ForEach($exercises) { $e in
                    Section { ExerciseFields(exercise: $e, units: units) { exercises.removeAll { $0.id == e.id } } }
                }

                Section {
                    HStack {
                        TextField(units.imperial ? "Bench 4x8 at 185" : "Bench 4x8 at 80", text: $newText)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("Add", action: add).disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("Add exercises") } footer: {
                    if let notRead {
                        Text("Couldn't read “\(notRead)”. Try sets and reps, like 3x10, or minutes.").foregroundStyle(Midnight.declining)
                    } else {
                        Text("Type them the way you'd say them. Separate several with commas.")
                    }
                }

                Section { WorkoutFeelFields(rating: $draft.rating, notes: $notes).padding(.vertical, 6) }
            }
            .scrollContentBackground(.hidden)
            .background(Midnight.sheet.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(elsewhere ? "Add details" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "Saving…" : "Save", action: save).disabled(saving || !valid) }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private var valid: Bool {
        let hasContent = elsewhere || !exercises.isEmpty || !newText.trimmingCharacters(in: .whitespaces).isEmpty
        return hasContent && (elsewhere || (minutes ?? 1) > 0)
    }

    private func add() {
        let text = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let log = QuickLogParser.parse(text, imperial: units.imperial)
        withAnimation { exercises += log.exercises }
        newText = log.unrecognized.joined(separator: ", ")
        notRead = log.unrecognized.first ?? (log.exercises.isEmpty ? text : nil)
    }

    private func save() {
        // Something typed but not added yet still counts.
        if !newText.isEmpty {
            add()
            if notRead != nil { return }
        }
        var w = draft
        w.name = w.name.trimmingCharacters(in: .whitespaces)
        w.exercises = exercises.isEmpty ? original.exercises.filter { Self.isPlaceholder($0, original) } : exercises
        // "Strength Training" becomes "Chest day" once we know what it was.
        if w.name.isEmpty || (w.name == original.name && w.name == WorkoutStyle.name(original.activityType ?? "") && original.strength.isEmpty && !w.strength.isEmpty) {
            w.name = WorkoutRecorder.name(w.exercises)
        }
        if !elsewhere {
            w.durationMinutes = minutes ?? WorkoutRecorder.estimatedMinutes(w.exercises)
            w.activityType = WorkoutRecorder.activityType(w.exercises)
        }
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        w.notes = n.isEmpty ? nil : n
        saving = true
        Task {
            await GymStore.shared.saveEdits(w, services: services)
            await services.refreshConsistency()
            dismiss()
        }
    }
}

private struct ExerciseFields: View {
    @Binding var exercise: GymExercise
    let units: UnitPrefs
    var onRemove: () -> Void

    var body: some View {
        HStack {
            TextField("Exercise", text: Binding(get: { exercise.name }, set: rename)).font(.headline)
            Button(role: .destructive, action: onRemove) { Image(systemName: "trash").frame(width: 44, height: 30) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(exercise.name)")
        }
        if exercise.isCardio {
            HStack(spacing: 16) {
                field("Minutes", $exercise.minutes)
                field(units.distanceUnit, Binding(get: { exercise.distanceMeters.map { $0 / units.toMeters(1) } }, set: { exercise.distanceMeters = $0.map(units.toMeters) }), decimal: true)
            }
        } else {
            HStack(spacing: 16) {
                field("Sets", Binding(get: { Double(exercise.sets) }, set: { exercise.sets = min(99, max(1, Int($0 ?? 1))) }))
                if exercise.holdSeconds != nil {
                    field("Seconds", Binding(get: { exercise.holdSeconds.map(Double.init) }, set: { exercise.holdSeconds = Int($0 ?? 0) }))
                } else {
                    field("Reps", Binding(get: { exercise.reps.map(Double.init) }, set: { exercise.reps = $0.map { Int($0) } }))
                }
                field(units.weightUnit, Binding(get: { exercise.weightKg.map { $0 / units.toKg(1) } }, set: { exercise.weightKg = $0.map(units.toKg) }), decimal: true)
            }
        }
        if !exercise.isCardio, exercise.weightKg != nil {
            Picker("Equipment", selection: Binding(get: { exercise.shownEquipment }, set: { exercise.equipment = $0 })) {
                if exercise.shownEquipment == nil { Text("Choose").tag(Equipment?.none) }
                Text("Barbell (bb)").tag(Equipment?.some(.barbell))
                Text("Dumbbell (db)").tag(Equipment?.some(.dumbbell))
                Text("Machine or cable (m)").tag(Equipment?.some(.machine))
                Text("Something else").tag(Equipment?.some(.other))
            }
        }
        if exercise.muscles.isEmpty || ExerciseLibrary.muscles(for: exercise.name) == nil, !exercise.isCardio {
            Picker("Main muscle", selection: Binding(get: { exercise.muscles.first }, set: { exercise.muscles = $0.map { [$0] } ?? [] })) {
                Text("Choose").tag(Muscle?.none)
                ForEach(Muscle.allCases) { Text($0.name).tag(Muscle?.some($0)) }
            }
        } else if !exercise.muscles.isEmpty {
            Text(exercise.muscles.map(\.shortName).joined(separator: " · ")).font(.caption).foregroundStyle(Midnight.accent)
        }
    }

    private func rename(_ name: String) {
        exercise.name = name
        if let e = Equipment.named(in: name) { exercise.equipment = e }
        if !exercise.isCardio, let m = ExerciseLibrary.muscles(for: name) { exercise.muscles = m }
    }

    private func field(_ label: String, _ value: Binding<Double?>, decimal: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Midnight.secondary)
            NumberField(label, value: value, decimal: decimal, alignment: .leading)
                .padding(.horizontal, 10).frame(minHeight: 40)
                .background(Midnight.track, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .frame(maxWidth: .infinity)
    }
}

/// A number box that updates as you type. (`TextField(value:format:)` waits
/// until you leave the field, so tapping Save could miss the last change.)
struct NumberField: View {
    let label: String
    @Binding var value: Double?
    var decimal = false
    var alignment: TextAlignment = .trailing
    @State private var text = ""

    init(_ label: String, value: Binding<Double?>, decimal: Bool = false, alignment: TextAlignment = .trailing) {
        self.label = label
        _value = value
        self.decimal = decimal
        self.alignment = alignment
    }

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(alignment)
            .accessibilityLabel(label)
            .onAppear { text = shown(value) }
            .onChange(of: text) { _, t in
                // Only real edits, so 185 lb isn't nudged by unit rounding.
                if t != shown(value) { value = number(t) }
            }
            .onChange(of: value) { _, v in
                if number(text) != v, shown(v) != text, !(v == nil && text.isEmpty) { text = shown(v) }
            }
    }

    /// Capped, so a slip of the finger can't overflow a whole number.
    private func number(_ t: String) -> Double? {
        Double(t.replacingOccurrences(of: ",", with: ".")).map { min($0, 99_999) }
    }

    private func shown(_ v: Double?) -> String {
        v.map { $0.formatted(.number.precision(.fractionLength(0...(decimal ? 1 : 0))).grouping(.never)) } ?? ""
    }
}
