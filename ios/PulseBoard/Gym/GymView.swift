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

    private var female: Bool {
        switch Profile.shared.body {
        case .female: return true
        case .male: return false
        case nil: return services.provider.biologicalSex() == .female
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ScreenTitle(title: "Gym") {
                    Button { logging = LogRequest() } label: { Label("Log workout", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(filled: true))
                }
                if gym.hasSamples { sampleBanner }
                map
                groups
                recent
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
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
    }

    private var map: some View {
        MidnightCard(radius: 28, padding: 18) {
            VStack(spacing: 16) {
                BodyMapView(statuses: gym.recovery.statuses, female: female, highlighted: selected) { selected = $0 }
                    .frame(maxHeight: 360)
                HStack(spacing: 0) {
                    ForEach(RecoveryStatus.allCases.reversed(), id: \.self) { s in
                        HStack(spacing: 5) {
                            StatusDot(color: s.color, size: 9)
                            Text(s.label).font(.caption).foregroundStyle(Midnight.secondary)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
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
            SectionHeader(title: "Recent workouts") {
                if gym.workouts.count > 5 {
                    NavigationLink("See all") { GymHistoryView() }.font(.subheadline.weight(.semibold))
                }
            }
            if gym.workouts.isEmpty {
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
            ForEach(gym.workouts.prefix(5)) { GymWorkoutCard(workout: $0) }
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
                    Spacer()
                    Text(GymFormat.when(workout.date)).font(.footnote).foregroundStyle(Midnight.secondary)
                }
                Text(GymFormat.summary(workout)).font(.subheadline).foregroundStyle(Midnight.secondary)
                if !workout.muscles.isEmpty {
                    Text(workout.muscles.map(\.shortName).joined(separator: " · "))
                        .font(.caption.weight(.semibold)).foregroundStyle(Midnight.accent)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct GymHistoryView: View {
    @State private var gym = GymStore.shared

    var body: some View {
        List {
            ForEach(gym.workouts) { w in
                GymWorkoutCard(workout: w)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions {
                        // Only entries kept by this app; Apple Health's are managed there.
                        if gym.logged.contains(where: { $0.id == w.id }) && w.healthKitID == nil {
                            Button("Delete", role: .destructive) { gym.delete(w) }
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Midnight.background)
        .navigationTitle("Workouts")
        .navigationBarTitleDisplayMode(.inline)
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
                Button(group.logLabel, action: onLog).buttonStyle(PrimaryButtonStyle())
                Text("Recovery is a simple estimate: green again 72 hours after you train a muscle.")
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
                    Text("\(GymFormat.when(hit.date)) · \(hit.workoutName)").font(.footnote).foregroundStyle(Midnight.secondary)
                    Text(hit.exercises.map(GymFormat.exercise).joined(separator: "\n")).font(.footnote).foregroundStyle(Midnight.secondary)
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

    static func detail(_ e: GymExercise, imperial: Bool? = nil) -> String {
        if e.isCardio {
            return [e.distanceMeters.map { distance($0) }, e.minutes.map { Fmt.duration(minutes: $0) }].compactMap { $0 }.joined(separator: ", ")
        }
        var out = e.reps.map { "\(e.sets) × \($0)" } ?? "\(e.sets) \(e.sets == 1 ? "set" : "sets")"
        if let kg = e.weightKg, let imperial {
            let v = imperial ? kg / 0.45359237 : kg
            out += " · \(v.formatted(.number.precision(.fractionLength(0...1)))) \(imperial ? "lb" : "kg")"
        }
        return out
    }

    static func distance(_ m: Double) -> String {
        Measurement(value: m, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    static func summary(_ w: GymWorkout) -> String {
        var parts: [String] = []
        if let m = w.durationMinutes { parts.append(Fmt.duration(minutes: m)) }
        if w.setCount > 0 {
            let n = w.exercises.filter { !$0.isCardio }.count
            parts.append("\(n) \(n == 1 ? "exercise" : "exercises")")
            parts.append("\(w.setCount) \(w.setCount == 1 ? "set" : "sets")")
        }
        if let d = w.exercises.compactMap(\.distanceMeters).max() { parts.append(distance(d)) }
        return parts.joined(separator: " · ")
    }
}

extension String {
    /// "Today" → "today", for use mid-sentence. Leaves "Mon, Dec 21" alone.
    var lowercasedFirst: String { self == "Today" || self == "Yesterday" ? lowercased() : self }
}
