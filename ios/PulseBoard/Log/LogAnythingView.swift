import SwiftUI
import PulseCore
import PulseKit

/// The + button: describe a workout, run, food, drink or weight in plain words.
/// It is read on the phone with simple rules and shown for a check before
/// saving. Food is looked up online, only when the user taps to do so.
struct LogAnythingView: View {
    let request: LogRequest
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var date = Date()
    @State private var saving = false
    @State private var error: String?
    @State private var other: Other?
    @State private var rating: Int?
    @State private var notes = ""
    /// Parts already saved, so trying again after an error doesn't log them twice.
    @State private var done: Set<MetricID> = []
    /// Nil until the user picks, so it follows whether a workout is in progress.
    @State private var chosen: Destination?
    @State private var gym = GymStore.shared
    @FocusState private var focused: Bool

    /// Where typed sets go.
    private enum Destination: Hashable { case live, recent, finished }

    private enum Other: Identifiable {
        case food(String), scan, forms
        var id: String {
            switch self {
            case .food(let t): return "food-\(t)"
            case .scan: return "scan"
            case .forms: return "forms"
            }
        }
    }

    private var units: UnitPrefs { UnitPrefs(settings.preferences) }
    private var parsed: QuickLog { QuickLogParser.parse(text, imperial: units.imperial, continuing: target?.lastExercise) }
    private var destination: Destination { chosen ?? (gym.live == nil ? .finished : .live) }
    /// The existing workout the sets join, if any.
    private var target: GymWorkout? {
        switch destination {
        case .live: return gym.live
        case .recent: return gym.justFinished
        case .finished: return nil
        }
    }

    private var examples: [String] {
        let w = units.imperial
        switch request.hint {
        case .chest: return [w ? "Bench 4x8 at 185" : "Bench 4x8 at 80", "Push ups 3x20"]
        case .shoulders: return [w ? "Lateral raise 3x15 at 20" : "Lateral raise 3x15 at 10", "Face pull 3x15"]
        case .back: return [w ? "Lat pulldown 4x10 at 140" : "Lat pulldown 4x10 at 65", "Pull ups 4x8"]
        case .arms: return [w ? "Barbell curl 3x10 at 65" : "Barbell curl 3x10 at 30", "Dips 3x12"]
        case .core: return ["Hanging leg raise 3x12", "Crunches 3x20"]
        case .legs: return [w ? "Squat 5x5 at 225" : "Squat 5x5 at 100", "Calf raise 4x15"]
        case nil: return [w ? "Bench 4x8 at 185, then 20 min on the bike" : "Bench 4x8 at 80, then 20 min on the bike",
                          "Fairlife shake 30g", w ? "3 glasses of water" : "500 ml of water", w ? "Ran 3 miles in 27 min" : "Ran 5 km in 27 min",
                          w ? "Weighed 182 lb" : "Weighed 82 kg"]
        }
    }

    var body: some View {
        let log = parsed
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Describe a workout, food, drink or your weight", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .font(.body)
                        .padding(16)
                        .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityLabel("What do you want to log?")

                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { suggestions } else { preview(log) }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Midnight.sheet.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                if !log.isEmpty {
                    Button(saving ? "Saving…" : "Save") { save(log) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(saving)
                        .pinnedBar(Midnight.sheet)
                }
            }
            .navigationTitle("Log anything")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
            .sheet(item: $other) { o in
                switch o {
                case .food(let t): FoodSearchView(start: .search(t)) { foodSaved(t) }
                case .scan: FoodSearchView(start: .scan) { foodSaved("") }
                case .forms:
                    NavigationStack {
                        LogHomeView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { other = nil } } }
                    }
                }
            }
        }
        .onAppear { focused = true }
        .interactiveDismissDisabled(saving)
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 0) {
                row("Find a food", "fork.knife", Midnight.calories) { other = .food("") }
                Divider().overlay(Midnight.divider)
                row("Scan a barcode", "barcode.viewfinder", Midnight.energy) { other = .scan }
                Divider().overlay(Midnight.divider)
                row("More: blood pressure, sleep, custom", "list.bullet", Midnight.strain) { other = .forms }
            }
            .padding(.horizontal, 16)
            .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            VStack(alignment: .leading, spacing: 10) {
                Text("Try one").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.secondary)
                ForEach(examples, id: \.self) { e in
                    Button(e) { text = e }.buttonStyle(PillButtonStyle())
                }
            }
            Label("Logging meals from a photo is coming later.", systemImage: "camera")
                .font(.footnote).foregroundStyle(Midnight.tertiary)
        }
    }

    private func row(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 26)
                Text(title).foregroundStyle(Midnight.text)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Midnight.tertiary)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func preview(_ log: QuickLog) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !log.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(log.exercises) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            line(e.name, GymFormat.detailWithWeight(e, imperial: units.imperial), spoken: GymFormat.spoken(e, imperial: units.imperial))
                            Text(e.muscles.isEmpty ? "Not matched to a muscle" : e.muscles.map(\.shortName).joined(separator: " · "))
                                .font(.caption).foregroundStyle(e.muscles.isEmpty ? Midnight.tertiary : Midnight.accent)
                            if let target {
                                Text(target.movementIndex(for: e) == nil ? "New in this workout" : "Joins your \(e.name) sets")
                                    .font(.caption).foregroundStyle(Midnight.secondary)
                            }
                        }
                    }
                    if let ml = log.waterML { line("Water", AttributedString(Fmt.value(ml, metric: MetricRegistry.type(.water)!))) }
                    if let kg = log.bodyWeightKg { line("Weight", AttributedString(Fmt.value(kg, metric: MetricRegistry.type(.bodyMass)!))) }
                    if !log.exercises.isEmpty {
                        Divider().overlay(Midnight.divider)
                        destinationPicker
                    }
                    // Sets joining a workout take their time from it.
                    if log.exercises.isEmpty || destination == .finished || log.waterML != nil || log.bodyWeightKg != nil {
                        Divider().overlay(Midnight.divider)
                        DatePicker("When", selection: $date, in: ...Date()).font(.subheadline)
                    }
                }
                .padding(16)
                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                if !log.exercises.isEmpty, destination == .finished {
                    WorkoutFeelFields(rating: $rating, notes: $notes)
                        .padding(16)
                        .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                Text(destination == .live && !log.exercises.isEmpty ? "The workout goes to Apple Health when you finish it in the Gym tab."
                     : "Saves to Apple Health when allowed.").font(.footnote).foregroundStyle(Midnight.tertiary)
            }
            ForEach(log.unrecognized, id: \.self) { s in
                VStack(alignment: .leading, spacing: 10) {
                    Text(s).font(.headline).foregroundStyle(Midnight.text)
                    if ExerciseLibrary.find(s) != nil || CardioLibrary.find(s) != nil {
                        Text("Add sets and reps, like 3x10, or minutes.").font(.footnote).foregroundStyle(Midnight.secondary)
                    }
                    Button("Find food") { other = .food(s) }.buttonStyle(PillButtonStyle(filled: true))
                    Text("Food? Its name is sent to two food databases to look it up.").font(.footnote).foregroundStyle(Midnight.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private var destinationPicker: some View {
        HStack {
            Text("Add to").font(.subheadline)
            Spacer()
            Picker("Add to", selection: Binding(get: { destination }, set: { chosen = $0 })) {
                Text(gym.live == nil ? "Start a workout" : "Current workout").tag(Destination.live)
                if let w = gym.justFinished { Text(w.name).tag(Destination.recent) }
                Text("New finished workout").tag(Destination.finished)
            }
            .labelsHidden()
        }
    }

    private func line(_ a: String, _ b: AttributedString, spoken: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(a).font(.headline).foregroundStyle(Midnight.text)
            Spacer()
            Text(b).font(.subheadline.monospacedDigit()).foregroundStyle(Midnight.secondary)
                .accessibilityLabel(spoken ?? String(b.characters))
        }
    }

    // MARK: Saving

    /// Takes a saved food out of the text, and closes when nothing is left.
    private func foodSaved(_ food: String) {
        other = nil
        if !food.isEmpty { text = text.replacingOccurrences(of: food, with: "", options: .caseInsensitive) }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: ",;. \n"))
        if text.isEmpty { dismiss() }
    }

    private func save(_ log: QuickLog) {
        saving = true
        let place = destination
        let recentID = gym.justFinished?.id
        Task {
            defer { saving = false }
            do {
                if let ml = log.waterML, !done.contains(.water) {
                    try await services.writer.log(.water, value: ml, at: date)
                    done.insert(.water)
                }
                if let kg = log.bodyWeightKg, !done.contains(.bodyMass) {
                    try await services.writer.log(.bodyMass, value: kg, at: date)
                    done.insert(.bodyMass)
                }
                if !log.exercises.isEmpty, !done.contains(.workout) {
                    switch place {
                    case .live: gym.addToLive(log.exercises)
                    case .recent:
                        if let recentID { await gym.add(log.exercises, to: recentID, services: services) } else { try await saveWorkout(log.exercises) }
                    case .finished: try await saveWorkout(log.exercises)
                    }
                    done.insert(.workout)
                }
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            await services.didWrite(Array(done))
            await services.refreshConsistency()
        }
    }

    private func saveWorkout(_ exercises: [GymExercise]) async throws {
        let minutes = WorkoutRecorder.estimatedMinutes(exercises)
        var workout = GymWorkout(date: date.addingTimeInterval(-minutes * 60), name: WorkoutRecorder.name(exercises), durationMinutes: minutes,
                                 exercises: exercises, rating: rating, notes: notes.isEmpty ? nil : notes,
                                 activityType: WorkoutRecorder.activityType(exercises))
        do {
            workout.healthKitID = try await WorkoutRecorder.writeToHealth(workout, services: services)
        } catch HealthWriteError.notAuthorized {
            // Saving workouts to Health is off: keep it in the app only.
        }
        GymStore.shared.add(workout)
    }
}
