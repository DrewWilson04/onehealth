import SwiftUI
import PulseCore
import PulseKit

/// Top of the Gym tab: start a workout, type each set as it's done, finish.
struct LiveWorkoutCard: View {
    var onEdit: (GymWorkout) -> Void
    var onDiscard: (GymWorkout) -> Void
    var onFinished: (UUID) -> Void
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @State private var gym = GymStore.shared
    @State private var text = ""
    @State private var problem: String?
    @State private var finishing = false
    @State private var note: String?
    @State private var noteFor: UUID?
    @FocusState private var typing: Bool

    private var imperial: Bool { UnitPrefs(settings.preferences).imperial }

    var body: some View {
        Group {
            if let w = gym.live { card(w) } else { start }
        }
        .confirmationDialog("Finish this workout?", isPresented: $finishing, titleVisibility: .visible) {
            Button("Finish and save") { finish() }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("If a watch recorded it too, the two merge when that recording arrives, even hours later.")
        }
        .alert("Not in Apple Health", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) {
            Button("OK") { if let id = noteFor { onFinished(id) } }
        } message: { Text(note ?? "") }
    }

    private var start: some View {
        MidnightCard {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Working out now?").font(.headline).foregroundStyle(Midnight.text)
                    Text("Log sets as you go. They merge with your watch's recording after.")
                        .font(.footnote).foregroundStyle(Midnight.secondary)
                }
                Spacer(minLength: 0)
                Button("Start") {
                    withAnimation { gym.startLive() }
                    typing = true
                }
                .buttonStyle(PillButtonStyle(filled: true))
                .accessibilityLabel("Start a workout")
            }
        }
    }

    private func card(_ w: GymWorkout) -> some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(w.name == GymWorkout.liveName ? "Current workout" : w.name).font(.headline).foregroundStyle(Midnight.text)
                    Spacer()
                    Text(w.date, style: .timer).font(.headline.monospacedDigit()).foregroundStyle(Midnight.accent)
                        .multilineTextAlignment(.trailing)
                }
                if w.plan?.isEmpty == false {
                    PlanChecklist(workout: w)
                    if !w.exercises.isEmpty { Divider().overlay(Midnight.divider) }
                }
                ForEach(w.exercises) { e in
                    HStack(alignment: .firstTextBaseline) {
                        Text(e.name).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                        Spacer()
                        Text(GymFormat.detailWithWeight(e, imperial: imperial)).font(.subheadline.monospacedDigit()).foregroundStyle(Midnight.secondary)
                            .accessibilityLabel(GymFormat.spoken(e, imperial: imperial))
                    }
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 10) {
                    TextField(placeholder(w), text: $text)
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit(add)
                        .padding(.horizontal, 14).frame(minHeight: 46)
                        .background(Midnight.track, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityLabel("Set you just did")
                    Button("Add", action: add)
                        .buttonStyle(PillButtonStyle(filled: true))
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let problem {
                    Text("Couldn't read “\(problem)”. Try weight and reps, like 185x8.").font(.footnote).foregroundStyle(Midnight.declining)
                }
                HStack(spacing: 10) {
                    if let last = w.lastExercise {
                        Button("Same set again") { repeatSet(last) }.buttonStyle(PillButtonStyle())
                    }
                    Spacer()
                    Menu {
                        if !w.exercises.isEmpty { Button("Edit sets", systemImage: "pencil") { onEdit(w) } }
                        Button("Discard workout", systemImage: "trash", role: .destructive) { onDiscard(w) }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More")
                    Button("Finish") { typing = false; finishing = true }
                        .buttonStyle(PillButtonStyle())
                        .disabled(w.exercises.isEmpty)
                }
            }
        }
    }

    private func placeholder(_ w: GymWorkout) -> String {
        if w.lastExercise != nil { return imperial ? "185x8, or a new exercise" : "80x8, or a new exercise" }
        return imperial ? "Bench 185x8" : "Bench 80x8"
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let log = QuickLogParser.parse(t, imperial: imperial, continuing: gym.live?.lastExercise)
        if !log.exercises.isEmpty { withAnimation { gym.addToLive(log.exercises) } }
        text = log.unrecognized.joined(separator: ", ")
        problem = log.unrecognized.first ?? (log.exercises.isEmpty ? t : nil)
        typing = true
    }

    private func repeatSet(_ last: GymExercise) {
        var e = last
        e.id = UUID()
        e.sets = 1
        withAnimation { gym.addToLive([e]) }
    }

    private func finish() {
        guard let id = gym.live?.id else { return }
        Task {
            note = await gym.finishLive(services: services)
            noteFor = id
            if note == nil { onFinished(id) }
        }
    }
}

/// Picks the workout to join with the one being looked at.
struct MergeWorkoutView: View {
    let workout: GymWorkout
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var gym = GymStore.shared

    var body: some View {
        let options = gym.mergeOptions(for: workout)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(options.isEmpty
                         ? "There's no other workout within a day of this one to merge with. A watch's recording shows up here once it reaches Apple Health."
                         : "Choose the other half. Sets from both are kept, and a watch's recording provides the time, calories and heart rate. You can separate them later.")
                        .font(.subheadline).foregroundStyle(Midnight.secondary)
                    ForEach(options) { o in
                        Button {
                            Task {
                                await gym.merge(workout, with: o, services: services)
                                await services.refreshConsistency()
                            }
                            dismiss()
                        } label: { GymWorkoutCard(workout: o) }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Merge with")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
