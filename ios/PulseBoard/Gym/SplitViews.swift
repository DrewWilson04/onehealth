import SwiftUI
import PulseCore
import PulseKit

/// Gym tab: the user's own splits, then the ready-made ones.
struct SplitsSection: View {
    @State private var store = SplitStore.shared
    @State private var building = false

    var body: some View {
        CollapsibleSection("Workout splits", key: "splits") {
            Button { building = true } label: { Label("Build", systemImage: "plus").frame(minHeight: 44) }
                .font(.subheadline.weight(.semibold))
                .accessibilityLabel("Build your own split")
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                if store.mine.isEmpty {
                    Text("Pick a ready-made plan, or build your own.").font(.footnote).foregroundStyle(Midnight.secondary)
                } else {
                    list("Yours", store.mine)
                }
                list("Ready-made", WorkoutSplit.readyMade)
            }
        }
        .sheet(isPresented: $building) { SplitEditView(split: nil) }
    }

    private func list(_ title: String, _ splits: [WorkoutSplit]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Midnight.secondary)
            MidnightCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(splits) { s in
                        if s.id != splits.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                        NavigationLink { SplitDetailView(id: s.id) } label: { row(s) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func row(_ s: WorkoutSplit) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.name).font(.headline).foregroundStyle(Midnight.text)
                Text(s.days.map(\.name).joined(separator: " · ")).font(.footnote).foregroundStyle(Midnight.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("\(s.days.count) \(s.days.count == 1 ? "day" : "days")").font(.footnote).foregroundStyle(Midnight.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Midnight.tertiary).accessibilityHidden(true)
        }
        .padding(16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One split: its days, each of which can be started as a workout.
struct SplitDetailView: View {
    let id: String
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var store = SplitStore.shared
    @State private var gym = GymStore.shared
    @State private var editing: WorkoutSplit?
    @State private var deleting = false
    @State private var copied = false

    private var imperial: Bool { UnitPrefs(settings.preferences).imperial }

    var body: some View {
        ScrollView {
            if let s = store.split(id) {
                VStack(alignment: .leading, spacing: 16) {
                    if let about = s.about { Text(about).font(.subheadline).foregroundStyle(Midnight.secondary) }
                    if gym.live != nil {
                        Text("Finish the workout you're in before starting another.").font(.footnote).foregroundStyle(Midnight.secondary)
                    }
                    ForEach(s.days) { day($0) }
                    if !store.isMine(id) {
                        Button {
                            store.save(s.copy())
                            withAnimation { copied = true }
                        } label: { Label(copied ? "Added to your splits" : "Add to my splits", systemImage: copied ? "checkmark" : "plus").frame(maxWidth: .infinity) }
                            .buttonStyle(PillButtonStyle())
                            .disabled(copied)
                        Text("Your copy can be changed any way you like.").font(.footnote).foregroundStyle(Midnight.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Midnight.background.ignoresSafeArea())
        .navigationTitle(store.split(id)?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.isMine(id) {
                Menu {
                    Button("Edit", systemImage: "pencil") { editing = store.split(id) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More")
            }
        }
        .sheet(item: $editing) { SplitEditView(split: $0) }
        .confirmationDialog("Delete this split?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.delete(id)
                dismiss()
            }
        } message: { Text("Workouts you did with it stay.") }
    }

    private func day(_ d: WorkoutSplit.Day) -> some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(d.name).font(.headline).foregroundStyle(Midnight.text)
                    Spacer()
                    Button("Start") {
                        gym.startLive(following: d)
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle(filled: true))
                    .disabled(gym.live != nil)
                    .accessibilityLabel("Start \(d.name)")
                }
                ForEach(d.exercises) { e in
                    HStack(alignment: .firstTextBaseline) {
                        Text(e.name).font(.subheadline).foregroundStyle(Midnight.text)
                        Spacer()
                        Text(GymFormat.detailWithWeight(e, imperial: imperial)).font(.subheadline.monospacedDigit()).foregroundStyle(Midnight.secondary)
                            .accessibilityLabel(GymFormat.spoken(e, imperial: imperial))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Build a split, or change one.
struct SplitEditView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkoutSplit
    /// What's typed in each day's "add exercises" box.
    @State private var typed: [UUID: String] = [:]
    @State private var unread: [UUID: String] = [:]
    private let original: WorkoutSplit
    private let isNew: Bool

    init(split: WorkoutSplit?) {
        let start = split ?? WorkoutSplit(name: "", days: [.init(name: "Day 1")])
        original = start
        isNew = split == nil
        _draft = State(initialValue: start)
    }

    private var units: UnitPrefs { UnitPrefs(settings.preferences) }
    private var hasTyped: Bool { typed.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Name, like Summer plan", text: $draft.name) }
                ForEach($draft.days) { $d in
                    Section {
                        HStack {
                            TextField("Day name", text: $d.name).font(.headline)
                            if draft.days.count > 1 {
                                Button(role: .destructive) { withAnimation { draft.days.removeAll { $0.id == d.id } } } label: {
                                    Image(systemName: "trash").frame(width: 44, height: 30)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(d.name)")
                            }
                        }
                        ForEach($d.exercises) { $e in
                            DisclosureGroup {
                                ExerciseFields(exercise: $e, units: units) { d.exercises.removeAll { $0.id == e.id } }
                            } label: {
                                HStack {
                                    Text(e.name)
                                    Spacer()
                                    Text(GymFormat.detailWithWeight(e, imperial: units.imperial)).foregroundStyle(Midnight.secondary)
                                }
                            }
                        }
                        .onMove { d.exercises.move(fromOffsets: $0, toOffset: $1) }
                        .onDelete { d.exercises.remove(atOffsets: $0) }
                        HStack {
                            TextField("Bench press 4x8, squats", text: Binding(get: { typed[d.id] ?? "" }, set: { typed[d.id] = $0 }))
                                .submitLabel(.done)
                                .onSubmit { add(to: d.id) }
                            Button("Add") { add(to: d.id) }
                                .buttonStyle(.borderless)
                                .disabled((typed[d.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    } footer: {
                        if let u = unread[d.id] {
                            Text("Couldn't read “\(u)”. Try sets and reps, like 3x10.").foregroundStyle(Midnight.declining)
                        }
                    }
                }
                Section {
                    Button("Add a day", systemImage: "plus") { withAnimation { draft.days.append(.init(name: "Day \(draft.days.count + 1)")) } }
                } footer: { Text("Type exercises separated by commas. Without sets and reps they get 3 × 10. Tap one to change it, swipe to remove it.") }
            }
            .scrollContentBackground(.hidden)
            .background(Midnight.sheet.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Build a split" : "Edit split")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(draft.cleaned() == nil && !hasTyped) }
            }
        }
        .interactiveDismissDisabled(draft != original || hasTyped)
    }

    private func add(to id: UUID) {
        guard let i = draft.days.firstIndex(where: { $0.id == id }), let text = typed[id], !text.isEmpty else { return }
        let r = WorkoutSplit.exercises(from: text, imperial: units.imperial)
        withAnimation { draft.days[i].exercises += r.found }
        typed[id] = r.unread.joined(separator: ", ")
        unread[id] = r.unread.first
    }

    private func save() {
        // Something typed but not added yet still counts.
        for d in draft.days { add(to: d.id) }
        guard !draft.days.contains(where: { unread[$0.id] != nil }), let s = draft.cleaned() else { return }
        SplitStore.shared.save(s)
        dismiss()
    }
}

/// The planned exercises of the workout in progress. Tap one after each set.
struct PlanChecklist: View {
    let workout: GymWorkout
    @State private var gym = GymStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(workout.plan ?? []) { e in
                let done = workout.setsDone(e), goal = e.isCardio ? 1 : e.sets
                Button { withAnimation { gym.addPlanned(e) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: done >= goal ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(done >= goal ? Midnight.accent : Midnight.secondary)
                        Text(e.name).font(.subheadline.weight(.semibold)).foregroundStyle(done >= goal ? Midnight.secondary : Midnight.text)
                        Spacer()
                        Text(e.isCardio ? GymFormat.detail(e) : "\(done) of \(goal)" + (e.reps.map { " × \($0)" } ?? ""))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Midnight.secondary)
                    }
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(e.name)
                .accessibilityValue("\(done) of \(goal) done")
                .accessibilityHint("Logs one set")
                .accessibilityAddTraits(.isButton)
            }
            Text("Tap after each set. For a new weight, type it below, like 185x8.").font(.footnote).foregroundStyle(Midnight.secondary)
        }
    }
}
