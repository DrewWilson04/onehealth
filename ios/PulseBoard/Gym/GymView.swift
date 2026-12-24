import SwiftUI
import PulseCore
import PulseKit

/// Gym tab: a body map colored by recovery, the muscle groups, and recent workouts.
struct GymView: View {
    @Environment(AppServices.self) private var services
    @Environment(IngestionStatus.self) private var status
    @State private var gym = GymStore.shared
    @State private var selected: MuscleGroup?
    @State private var logging: LogRequest?
    /// Set by "Log chest work"; opened once the muscle sheet has closed.
    @State private var nextLog: LogRequest?
    @State private var viewing: UUID?
    @State private var editing: GymWorkout?
    @State private var deleting: GymWorkout?
    /// Recent workout whose Edit and Delete buttons are showing.
    @State private var openRow: UUID?
    @State private var explaining = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ScreenTitle(title: "Gym") {
                    Button { logging = LogRequest() } label: { Label("Log workout", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(filled: true))
                }
                LiveWorkoutCard(onEdit: { editing = $0 }, onDiscard: { deleting = $0 }, onFinished: { viewing = $0 })
                if gym.hasSamples { sampleBanner }
                map
                groups
                recent
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .midnightScreen()
        .loadWhenActive("\(status.dataRevision)") { await gym.refresh(services: services) }
        .sheet(item: $selected, onDismiss: { logging = nextLog; nextLog = nil }) { g in
            MuscleGroupSheet(group: g) {
                nextLog = LogRequest(hint: g)
                selected = nil
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(Midnight.sheet)
        }
        .sheet(item: $logging) { LogAnythingView(request: $0) }
        .sheet(item: $editing) { WorkoutEditView(workout: $0) }
        .sheet(isPresented: $explaining) { RecoveryInfoView() }
        .confirmDelete($deleting)
        .navigationDestination(item: $viewing) { WorkoutOverviewView(workoutID: $0) }
    }

    private var map: some View {
        MidnightCard(radius: 28, padding: 18) {
            VStack(spacing: 16) {
                BodyMapView(statuses: gym.recovery.statuses, female: BodyPicker.isFemale(services), highlighted: selected) { selected = $0 }
                    .frame(maxHeight: 360)
                legend
                Button { explaining = true } label: { Label("How recovery colors work", systemImage: "info.circle") }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 32)
            }
        }
    }

    /// One line where it fits (iPad), then two, then a list for large text.
    private var legend: some View {
        let all = Array(RecoveryStatus.allCases.reversed())
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { ForEach(all, id: \.self) { legendItem($0) } }
            VStack(spacing: 8) {
                HStack(spacing: 14) { ForEach(all.prefix(3), id: \.self) { legendItem($0) } }
                HStack(spacing: 14) { ForEach(all.dropFirst(3), id: \.self) { legendItem($0) } }
            }
            VStack(alignment: .leading, spacing: 8) { ForEach(all, id: \.self) { legendItem($0) } }
        }
    }

    private func legendItem(_ s: RecoveryStatus) -> some View {
        HStack(spacing: 5) {
            StatusDot(color: s.color, size: 9)
            Text(s.label).font(.caption).foregroundStyle(Midnight.secondary).lineLimit(1).fixedSize()
        }
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Muscle groups", subtitle: "Tap one to see when you last hit each part.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(MuscleGroup.allCases) { g in
                    let s = gym.recovery.summary(g)
                    Button { selected = g } label: {
                        MidnightCard(radius: 18, padding: 14) {
                            HStack(spacing: 12) {
                                StatusDot(color: s.status.color, size: 12)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.name).font(.headline).foregroundStyle(Midnight.text)
                                    Text(s.label).font(.footnote).foregroundStyle(Midnight.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recent workouts", subtitle: gym.finished.isEmpty ? nil : "Swipe right to edit or delete, left for the overview.") {
                if gym.finished.count > 5 {
                    NavigationLink("See all") { GymHistoryView() }.font(.subheadline.weight(.semibold))
                }
            }
            if gym.finished.isEmpty {
                MidnightCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("No workouts yet").font(.headline).foregroundStyle(Midnight.text)
                        Text("Log one, or record it on your Apple Watch. Your muscle map updates as you train.")
                            .font(.subheadline).foregroundStyle(Midnight.secondary)
                        Button("Explore with a sample week") { withAnimation { gym.loadSampleWeek() } }
                            .buttonStyle(PillButtonStyle())
                    }
                }
            }
            ForEach(gym.finished.prefix(5)) { w in
                SwipeWorkoutRow(workout: w, openRow: $openRow) { viewing = w.id } onEdit: { editing = w } onDelete: { deleting = w }
            }
        }
    }

    private var sampleBanner: some View {
        MidnightCard(radius: 18, padding: 14) {
            HStack {
                Text("You're looking at sample workouts.").font(.subheadline).foregroundStyle(Midnight.secondary)
                Spacer()
                Button("Remove") { withAnimation { gym.removeSamples() } }.font(.subheadline.weight(.bold))
            }
        }
    }
}

/// Opens the log sheet, optionally from a muscle group.
struct LogRequest: Identifiable {
    let id = UUID()
    var hint: MuscleGroup?
}

struct GymWorkoutCard: View {
    let workout: GymWorkout

    var body: some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(workout.name).font(.headline).foregroundStyle(Midnight.text)
                    if let r = workout.rating {
                        Text("\(r)/\(GymWorkout.maxRating)").font(.caption.weight(.bold)).foregroundStyle(Midnight.secondary)
                            .accessibilityLabel("Effort \(r) of \(GymWorkout.maxRating)")
                    }
                    Spacer()
                    Text(GymFormat.when(workout.date)).font(.footnote).foregroundStyle(Midnight.secondary)
                }
                Text(GymFormat.summary(workout)).font(.subheadline).foregroundStyle(Midnight.secondary)
                if !workout.muscles.isEmpty {
                    Text(workout.muscles.map(\.shortName).joined(separator: " · "))
                        .font(.caption.weight(.semibold)).foregroundStyle(Midnight.accent)
                } else if workout.needsDetails {
                    Label("Add what you did", systemImage: "square.and.pencil").font(.caption.weight(.semibold)).foregroundStyle(Midnight.energy)
                }
                if workout.awaitsRecording == true {
                    Label("Waiting for your watch's recording", systemImage: "applewatch").font(.caption.weight(.semibold)).foregroundStyle(Midnight.energy)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct GymHistoryView: View {
    @State private var gym = GymStore.shared
    @State private var viewing: UUID?
    @State private var editing: GymWorkout?
    @State private var deleting: GymWorkout?

    var body: some View {
        List {
            ForEach(gym.finished) { w in
                Button { viewing = w.id } label: { GymWorkoutCard(workout: w) }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        // No destructive role: the row must stay until the user confirms.
                        Button { deleting = w } label: { Label("Delete", systemImage: "trash") }.tint(Color(hex: 0xC93043))
                        Button { editing = w } label: { Label("Edit", systemImage: "pencil") }.tint(Midnight.tertiary)
                    }
                    .swipeActions(edge: .trailing) {
                        Button { viewing = w.id } label: { Label("Overview", systemImage: "figure.stand") }.tint(Midnight.strain)
                    }
            }
            if gym.hiddenCount > 0 {
                Button("Show \(gym.hiddenCount) hidden \(gym.hiddenCount == 1 ? "workout" : "workouts")") { withAnimation { gym.unhideAll() } }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Midnight.background)
        .navigationTitle("Workouts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { WorkoutEditView(workout: $0) }
        .confirmDelete($deleting)
        .navigationDestination(item: $viewing) { WorkoutOverviewView(workoutID: $0) }
    }
}

/// One group's parts: when each was last hit, with what, and when it's ready.
struct MuscleGroupSheet: View {
    let group: MuscleGroup
    var onLog: () -> Void
    @State private var gym = GymStore.shared

    var body: some View {
        let r = gym.recovery
        let s = r.summary(group)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.name).font(Midnight.display(28)).foregroundStyle(Midnight.text)
                    HStack(spacing: 7) {
                        StatusDot(color: s.status.color)
                        Text(r.lastHit(group).map { "\(s.label) · last hit \(GymFormat.when($0.date).lowercasedFirst)" } ?? "Nothing logged yet")
                            .font(.subheadline).foregroundStyle(Midnight.secondary)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(group.muscles) { m in
                        if m != group.muscles.first { Divider().overlay(Midnight.divider) }
                        row(m, r)
                    }
                }
                Text("Try \(ExerciseLibrary.ideas(for: r.readyMuscles(group).isEmpty ? group.muscles : r.readyMuscles(group)).joined(separator: ", ").lowercased()).")
                    .font(.subheadline).foregroundStyle(Midnight.text)
                Button(group.logLabel, action: onLog).buttonStyle(PrimaryButtonStyle())
                Text("Recovery is an estimate from how many sets you did and how hard you rated them.")
                    .font(.caption).foregroundStyle(Midnight.tertiary)
            }
            .padding(24)
        }
    }

    private func row(_ m: Muscle, _ r: GymRecovery) -> some View {
        let hit = r.lastHit(m)
        return HStack(alignment: .top, spacing: 12) {
            StatusDot(color: r.status(m).color, size: 12).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(m.name).font(.headline).foregroundStyle(Midnight.text)
                    Spacer()
                    Text(GymFormat.ready(r.readyDate(m))).font(.footnote.weight(.semibold)).foregroundStyle(Midnight.secondary)
                }
                if let hit {
                    if r.status(m) == .overworked {
                        Text("Lifted again while it was red").font(.footnote.weight(.semibold)).foregroundStyle(RecoveryStatus.overworked.color)
                    }
                    Text("\(GymFormat.when(hit.date)) · \(hit.workoutName)").font(.footnote).foregroundStyle(Midnight.secondary)
                    Text(hit.exercises.map { GymFormat.exercise($0) }.joined(separator: "\n")).font(.footnote).foregroundStyle(Midnight.secondary)
                } else {
                    Text("Not logged yet").font(.footnote).foregroundStyle(Midnight.tertiary)
                }
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

enum GymFormat {
    static func when(_ d: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(d) { return "Today" }
        if calendar.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func ready(_ d: Date?, calendar: Calendar = .current) -> String {
        guard let d else { return "Ready" }
        if calendar.isDateInToday(d) { return "Ready later today" }
        if calendar.isDateInTomorrow(d) { return "Ready tomorrow" }
        return "Ready " + d.formatted(.dateTime.weekday(.abbreviated))
    }

    /// "Bench press 4 × 8" / "Run 5 km, 27 min".
    static func exercise(_ e: GymExercise) -> String {
        let d = detail(e)
        return d.isEmpty ? e.name : "\(e.name) \(d)"
    }

    /// Sets and reps, time or distance, without the weight.
    static func detail(_ e: GymExercise) -> String {
        if e.isCardio {
            return [e.distanceMeters.map { distance($0) }, e.minutes.map { Fmt.duration(minutes: $0) }].compactMap { $0 }.joined(separator: ", ")
        }
        var out = "\(e.sets) \(e.sets == 1 ? "set" : "sets")"
        if let r = e.reps { out = "\(e.sets) × \(r)" }
        if let s = e.holdSeconds { out = (e.sets == 1 ? "" : "\(e.sets) × ") + (s >= 120 && s % 60 == 0 ? "\(s / 60) min" : "\(s) sec") }
        return out
    }

    /// "4 × 8 · 185 lb", with a small raised bb, db or m after the number.
    static func detailWithWeight(_ e: GymExercise, imperial: Bool) -> AttributedString {
        var out = AttributedString(detail(e))
        if !e.isCardio, let kg = e.weightKg { out += AttributedString(" · ") + weight(kg, e.shownEquipment, imperial: imperial) }
        return out
    }

    static func weight(_ kg: Double, _ equipment: Equipment?, imperial: Bool) -> AttributedString {
        var out = AttributedString(number(kg, imperial: imperial))
        if let label = equipment?.label {
            var raised = AttributedString(label)
            raised.font = .caption2.weight(.semibold)
            raised.baselineOffset = 5
            out += raised
        }
        return out + AttributedString(imperial ? " lb" : " kg")
    }

    /// The same for VoiceOver: "4 × 8, 185 lb, dumbbell".
    static func spoken(_ e: GymExercise, imperial: Bool) -> String {
        guard !e.isCardio, let kg = e.weightKg else { return detail(e) }
        let with = e.shownEquipment.flatMap { $0.label == nil ? nil : ", \($0.rawValue)" } ?? ""
        return "\(detail(e)), \(number(kg, imperial: imperial)) \(imperial ? "lb" : "kg")\(with)"
    }

    private static func number(_ kg: Double, imperial: Bool) -> String {
        (imperial ? kg / 0.45359237 : kg).formatted(.number.precision(.fractionLength(0...1)))
    }

    static func distance(_ m: Double) -> String {
        Measurement(value: m, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    static func summary(_ w: GymWorkout) -> String {
        var parts: [String] = []
        if let m = w.durationMinutes { parts.append(Fmt.duration(minutes: m)) }
        if w.setCount > 0 {
            let n = Set(w.strength.map(\.name)).count
            parts.append("\(n) \(n == 1 ? "exercise" : "exercises")")
            parts.append("\(w.setCount) \(w.setCount == 1 ? "set" : "sets")")
        }
        if let d = w.distanceMeters { parts.append(distance(d)) }
        if let e = w.energyKcal { parts.append("\(Int(e.rounded())) kcal") }
        return parts.joined(separator: " · ")
    }
}

extension String {
    /// "Today" → "today", for use mid-sentence. Leaves "Mon, Dec 21" alone.
    var lowercasedFirst: String { self == "Today" || self == "Yesterday" ? lowercased() : self }
}
