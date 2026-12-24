import SwiftUI
import MapKit
import PulseCore
import PulseKit

/// Everything about one workout: the muscles it hit on a detailed figure, its
/// numbers and route, how hard it was, notes and exercises.
struct WorkoutOverviewView: View {
    let workoutID: UUID
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var gym = GymStore.shared
    @State private var selected: Muscle?
    @State private var editing: GymWorkout?
    @State private var deleting: GymWorkout?
    @State private var route: [CLLocationCoordinate2D] = []
    @State private var notes = ""
    @State private var merging: GymWorkout?
    @State private var separating = false
    @State private var saveNote: String?

    private var workout: GymWorkout? { gym.workouts.first { $0.id == workoutID } }
    private var imperial: Bool { UnitPrefs(settings.preferences).imperial }

    var body: some View {
        ScrollView {
            if let w = workout {
                VStack(alignment: .leading, spacing: 28) {
                    header(w)
                    if w.awaitsRecording == true { waiting(w) }
                    muscles(w)
                    stats(w)
                    if route.count > 1 { map }
                    feel(w)
                    exercises(w)
                    if !w.isSample { together(w) }
                    Button("Delete workout", role: .destructive) { deleting = w }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.heart)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(20)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Midnight.background.ignoresSafeArea())
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Edit") { saveNotes(); editing = workout }.disabled(workout == nil) }
        }
        .sheet(item: $editing, onDismiss: { notes = workout?.notes ?? "" }) { WorkoutEditView(workout: $0) }
        .confirmDelete($deleting) { dismiss() }
        .sheet(item: $merging, onDismiss: { notes = workout?.notes ?? "" }) { MergeWorkoutView(workout: $0) }
        .alert("Separate these workouts?", isPresented: $separating) {
            Button("Separate") {
                guard let w = workout else { return }
                gym.separate(w)
                notes = workout?.notes ?? ""
                Task { await services.refreshConsistency() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Both go back to how they were before merging. Changes made since then are lost.") }
        .alert("Not in Apple Health", isPresented: Binding(get: { saveNote != nil }, set: { if !$0 { saveNote = nil } })) {
            Button("OK") {}
        } message: { Text(saveNote ?? "") }
        .task {
            notes = workout?.notes ?? ""
            await loadRoute()
        }
        .task(id: notes) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { saveNotes() }
        }
        .onDisappear { saveNotes() }
    }

    private func header(_ w: GymWorkout) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(w.name).font(Midnight.display(30)).tracking(-0.5).foregroundStyle(Midnight.text)
                .accessibilityAddTraits(.isHeader)
            Text("\(GymFormat.when(w.date)) at \(w.date.formatted(date: .omitted, time: .shortened))")
                .font(.subheadline).foregroundStyle(Midnight.secondary)
            if w.recordedElsewhere == true, let s = w.sourceName {
                Label("Recorded by \(s)", systemImage: "applewatch").font(.footnote).foregroundStyle(Midnight.secondary)
            }
        }
    }

    // MARK: Merging

    private func waiting(_ w: GymWorkout) -> some View {
        MidnightCard(radius: 18, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Waiting for your watch's recording", systemImage: "applewatch").font(.headline).foregroundStyle(Midnight.text)
                Text("Stop the workout on your watch and let it sync. They merge once it reaches Apple Health.")
                    .font(.subheadline).foregroundStyle(Midnight.secondary)
                Button("Save without it") {
                    saveNotes()
                    Task { saveNote = await gym.saveToHealth(w.id, services: services) }
                }
                .buttonStyle(PillButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func together(_ w: GymWorkout) -> some View {
        VStack(spacing: 4) {
            Button("Merge with another workout") { saveNotes(); merging = workout }
                .frame(maxWidth: .infinity, minHeight: 44)
            if w.mergedFrom != nil {
                Button("Separate merged workouts") { saveNotes(); separating = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    // MARK: Muscles

    private func muscles(_ w: GymWorkout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Muscles hit", subtitle: w.muscles.isEmpty ? nil : "Brighter means more of the work. Tap a muscle to see what hit it.")
            MidnightCard(radius: 28, padding: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    BodyModelView(workout: w, female: BodyPicker.isFemale(services), selected: $selected)
                        .frame(maxHeight: 420)
                        .frame(maxWidth: .infinity)
                    if w.muscles.isEmpty {
                        Text("We don't know what you trained yet. Add your exercises to light up the muscles.")
                            .font(.subheadline).foregroundStyle(Midnight.secondary)
                        Button("Add exercises") { editing = w }.buttonStyle(PillButtonStyle(filled: true))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(w.muscles.sorted { w.focus($0) > w.focus($1) }) { m in
                                Divider().overlay(Midnight.divider)
                                muscleRow(m, w)
                            }
                        }
                    }
                }
            }
        }
    }

    private func muscleRow(_ m: Muscle, _ w: GymWorkout) -> some View {
        let hits = w.exercises.filter { $0.muscles.contains(m) }
        let sets = hits.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets }
        let main = hits.contains { $0.muscles.first == m }
        let open = selected == m
        return Button { withAnimation(.easeOut(duration: 0.15)) { selected = open ? nil : m } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(m.name).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                    Spacer()
                    Text([sets > 0 ? "\(sets) \(sets == 1 ? "set" : "sets")" : nil, main ? "main" : "helping"].compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote).foregroundStyle(Midnight.secondary)
                }
                ProgressBar(progress: w.focus(m), color: Midnight.accent.opacity(BodyModel.shade(w.focus(m))))
                if open {
                    ForEach(hits) { e in
                        Text(AttributedString("\(e.name) ") + GymFormat.detailWithWeight(e, imperial: imperial))
                            .font(.footnote).foregroundStyle(Midnight.secondary)
                            .accessibilityLabel("\(e.name) \(GymFormat.spoken(e, imperial: imperial))")
                    }
                    if let d = gym.recovery.readyDate(m) {
                        Text("\(GymFormat.ready(d)) (estimate)").font(.footnote).foregroundStyle(gym.recovery.status(m).color)
                    }
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(open ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Numbers

    private struct Stat: Identifiable {
        let id: String
        let value: String
    }

    private func numbers(_ w: GymWorkout) -> [Stat] {
        var out: [Stat] = []
        if let m = w.durationMinutes { out.append(Stat(id: "Time", value: Fmt.duration(minutes: m))) }
        if let d = w.distanceMeters {
            out.append(Stat(id: "Distance", value: GymFormat.distance(d)))
            if let m = w.durationMinutes, w.activityType == "running" || w.activityType == "walking", d > 200 {
                let per = imperial ? 1609.344 : 1000
                let seconds = Int((m * 60 / (d / per)).rounded())
                out.append(Stat(id: "Pace", value: "\(seconds / 60):\(String(format: "%02d", seconds % 60)) /\(imperial ? "mi" : "km")"))
            }
        }
        if w.setCount > 0 { out.append(Stat(id: "Sets", value: "\(w.setCount)")) }
        if w.volumeKg > 0 {
            let v = imperial ? w.volumeKg / 0.45359237 : w.volumeKg
            out.append(Stat(id: "Total lifted", value: "\(Int(v.rounded()).formatted()) \(imperial ? "lb" : "kg")"))
        }
        if let e = w.energyKcal { out.append(Stat(id: "Calories", value: "\(Int(e.rounded()))")) }
        if let hr = w.averageHeartRate { out.append(Stat(id: "Avg heart rate", value: "\(Int(hr.rounded())) bpm")) }
        return out
    }

    @ViewBuilder private func stats(_ w: GymWorkout) -> some View {
        let all = numbers(w)
        if !all.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(all) { s in
                    MidnightCard(radius: 18, padding: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.value).font(Midnight.display(22)).foregroundStyle(Midnight.text).lineLimit(1).minimumScaleFactor(0.7)
                            Text(s.id).font(.footnote).foregroundStyle(Midnight.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Where")
            Map { MapPolyline(coordinates: route).stroke(Midnight.accent, lineWidth: 4) }
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityLabel("Map of your route")
        }
    }

    private func loadRoute() async {
        for id in workout?.allHealthIDs ?? [] {
            guard let points = try? await services.provider.route(forWorkoutID: id), points.count > 1 else { continue }
            route = points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            return
        }
    }

    // MARK: Your details

    private func feel(_ w: GymWorkout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MidnightCard {
                WorkoutFeelFields(rating: Binding(get: { workout?.rating }, set: { r in
                    guard var w = workout else { return }
                    w.rating = r
                    gym.update(w)
                }), notes: $notes)
            }
            Text("A harder workout needs longer to recover from, so your rating changes the muscle map.")
                .font(.caption).foregroundStyle(Midnight.tertiary)
        }
    }

    private func saveNotes() {
        guard var w = workout else { return }
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard n != w.notes ?? "" else { return }
        w.notes = n.isEmpty ? nil : n
        gym.update(w)
    }

    private func exercises(_ w: GymWorkout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Exercises") {
                Button(w.strength.isEmpty ? "Add" : "Edit") { saveNotes(); editing = workout }.font(.subheadline.weight(.semibold))
            }
            MidnightCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(w.exercises) { e in
                        if e.id != w.exercises.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(e.name).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                                if !e.muscles.isEmpty {
                                    Text(e.muscles.map(\.shortName).joined(separator: " · ")).font(.caption).foregroundStyle(Midnight.secondary)
                                }
                            }
                            Spacer()
                            Text(GymFormat.detailWithWeight(e, imperial: imperial)).font(.subheadline.monospacedDigit()).foregroundStyle(Midnight.secondary)
                                .accessibilityLabel(GymFormat.spoken(e, imperial: imperial))
                        }
                        .padding(16)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// Opened from the badge on Today: workouts another app or device recorded.
struct AddDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var gym = GymStore.shared
    /// Kept while open, so a workout doesn't vanish the moment it's rated.
    @State private var list: [GymWorkout] = []

    var body: some View {
        NavigationStack {
            Group {
                if list.count == 1, let only = list.first {
                    WorkoutOverviewView(workoutID: only.id)
                        .safeAreaInset(edge: .bottom) { skipButton([only], "Nothing to add") }
                } else {
                    many
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear { if list.isEmpty { list = gym.needingDetails } }
    }

    private var many: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recorded by your other apps and devices this week. Open one to add exercises, a rating or notes.")
                    .font(.subheadline).foregroundStyle(Midnight.secondary)
                ForEach(list) { w in
                    let current = gym.workouts.first { $0.id == w.id } ?? w
                    NavigationLink { WorkoutOverviewView(workoutID: w.id) } label: { GymWorkoutCard(workout: current) }.buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .background(Midnight.background.ignoresSafeArea())
        .navigationTitle("Add details")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { skipButton(list, "Nothing to add to these") }
    }

    private func skipButton(_ ws: [GymWorkout], _ title: String) -> some View {
        Button(title) {
            ws.forEach(gym.skipDetails)
            dismiss()
        }
        .buttonStyle(PillButtonStyle())
        .pinnedBar(Midnight.background)
    }
}
