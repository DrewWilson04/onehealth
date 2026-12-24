import SwiftUI
import PulseCore
import PulseKit

/// First-run setup: agreements, name, Apple Health, about you, goals, friends,
/// notifications, baseline. Also shown to existing users when the terms version changes.
struct SetupView: View {
    enum Step: Int, CaseIterable { case welcome, agree, name, health, you, goals, friends, notifications, baseline }

    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(IngestionStatus.self) private var status

    @State private var step: Step = .welcome
    @State private var baseline = SetupBaseline()
    @State private var busy = false
    @State private var error: String?

    // Answers
    @State private var oldEnough = false
    @State private var agreed = false
    @State private var understands = false
    @State private var name = ""
    @State private var weight: Double?
    @State private var weightEdited = false
    @State private var editingBirthday = false
    @State private var steps = 8000.0
    @State private var exercise = 30.0
    @State private var sleepHours = 8.0
    @State private var goalsEdited = false
    @State private var notify = NotificationLevel.few
    @State private var document: LegalDocument?
    @FocusState private var typing: Bool

    private var units: UnitPrefs { UnitPrefs(settings.preferences) }

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { content }
                    .padding(24)
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(step)
            bottom
        }
        .background(Midnight.background.ignoresSafeArea())
        .sheet(item: $document) { d in
            NavigationStack {
                LegalView(document: d).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { document = nil } } }
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
        .onAppear { name = services.friends.displayName }
        .task(id: status.dataRevision) {
            guard services.hasCompletedOnboarding else { return }
            await baseline.load(services: services)
            prefill()
        }
    }

    // MARK: Chrome

    private var top: some View {
        HStack(spacing: 16) {
            Button { back() } label: { Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44) }
                .opacity(step == .welcome ? 0 : 1)
                .disabled(step == .welcome || busy)
                .accessibilityLabel("Back")
            ProgressBar(progress: Double(step.rawValue + 1) / Double(Step.allCases.count), color: Midnight.accent)
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 12)
    }

    private var bottom: some View {
        VStack(spacing: 6) {
            Button(buttonTitle) { next() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canContinue || busy)
                .opacity(canContinue ? 1 : 0.4)
            if step == .health {
                Button("Not now") { move(1) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).disabled(busy)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
    }

    private var buttonTitle: String {
        switch step {
        case .welcome: return "Get started"
        case .agree: return "Agree and continue"
        case .health: return busy ? "Connecting…" : "Connect Apple Health"
        case .baseline: return "Open \(PulseKitConfig.appName)"
        default: return busy ? "Saving…" : "Continue"
        }
    }

    private var canContinue: Bool {
        switch step {
        case .agree: return oldEnough && agreed && understands
        case .name: return !FriendName.clean(name).isEmpty
        default: return true
        }
    }

    private func back() { typing = false; move(-1) }

    private func move(_ by: Int) {
        if let s = Step(rawValue: step.rawValue + by) { withAnimation { step = s } }
    }

    private func next() {
        typing = false
        switch step {
        case .agree:
            Profile.shared.acceptedTermsVersion = Profile.currentTermsVersion
            // Someone who only had to accept new terms is done here.
            if !Profile.shared.setupComplete { move(1) }
        case .name:
            services.friends.displayName = FriendName.clean(name)
            move(1)
        case .health: run { try await services.requestHealthAccess() }
        case .you: run { try await saveWeight() }
        case .goals:
            saveGoals()
            move(1)
        // If iOS says no, setup goes on; Account explains how to allow them.
        case .notifications: run { await Notifier.shared.choose(notify) }
        case .baseline:
            Profile.shared.setupComplete = true
            Task { await services.refreshConsistency() }
        default: move(1)
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await work(); move(1) } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .agree: agree
        case .name: nameStep
        case .health: health
        case .you: you
        case .goals: goals
        case .friends: friends
        case .notifications: notifications
        case .baseline: building
        }
    }

    private func title(_ t: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(Midnight.display(32)).tracking(-0.6).foregroundStyle(Midnight.text).accessibilityAddTraits(.isHeader)
            Text(detail).font(.body).foregroundStyle(Midnight.secondary)
        }
    }

    private func point(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.headline).foregroundStyle(color).frame(width: 40, height: 40)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Midnight.text)
                Text(detail).font(.subheadline).foregroundStyle(Midnight.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var welcome: some View {
        Group {
            title("Welcome to \(PulseKitConfig.appName)", "Your health, training and goals in one place. Setup takes about two minutes.")
            point("gauge.with.dots.needle.67percent", Midnight.accent, "Know how today looks", "Readiness, sleep, strain and energy from the devices you already use.")
            point("figure.strengthtraining.traditional", Midnight.steps, "Train the right muscles", "See what's recovered and what you just hit.")
            point("trophy.fill", Midnight.energy, "Stay consistent with friends", "Build a streak and compete on the numbers you pick.")
        }
    }

    private var agree: some View {
        Group {
            title("Before you start", "Please read these and check each one.")
            VStack(spacing: 0) {
                check($oldEnough, "I'm at least 13 years old (16 in the EEA or UK), and if I'm under 18 a parent or guardian agrees to me using this app.")
                Divider().overlay(Midnight.divider)
                check($understands, "I understand this app isn't a medical device. Its scores are estimates, and I'll talk to a doctor before changing how I exercise, eat or treat a condition.")
                Divider().overlay(Midnight.divider)
                check($agreed, "I agree to the Terms of Service and have read the Privacy Policy.")
            }
            .padding(.horizontal, 16)
            .background(Midnight.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            HStack(spacing: 12) {
                Button("Terms of Service") { document = .terms }.buttonStyle(PillButtonStyle())
                Button("Privacy Policy") { document = .privacy }.buttonStyle(PillButtonStyle())
            }
        }
    }

    private func check(_ on: Binding<Bool>, _ text: String) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: on.wrappedValue ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(on.wrappedValue ? Midnight.accent : Midnight.tertiary)
                Text(text).font(.subheadline).foregroundStyle(Midnight.text).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }

    private var nameStep: some View {
        Group {
            title("What should we call you?", "Friends see this name in competitions. A first name or nickname is fine.")
            TextField("Name", text: $name)
                .textContentType(.givenName)
                .submitLabel(.continue)
                .focused($typing)
                .onSubmit { if canContinue { next() } }
                .font(.title3.weight(.semibold))
                .padding(18)
                .background(Midnight.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .onAppear { typing = true }
    }

    private var health: some View {
        Group {
            title("Connect Apple Health", "Next, Apple asks which data to share. Turn on what you're comfortable with; you can change it later in the Health app.")
            point("arrow.down.heart.fill", Midnight.heart, "We read", "Activity, workouts, sleep, heart, body and nutrition, to show your numbers and scores.")
            point("square.and.pencil", Midnight.accent, "We save", "Only what you log here, like workouts, water, food and weight.")
            point("lock.fill", Midnight.improving, "It stays with you", "Everything is worked out on your phone. There's no \(PulseKitConfig.appName) server, no ads and nothing is sold.")
        }
    }

    private var you: some View {
        Group {
            title("About you", "Filled in from Apple Health where we could.")
            BodyPicker().padding(16).background(Midnight.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(spacing: 0) {
                HStack {
                    Text("Weight").foregroundStyle(Midnight.text)
                    Spacer()
                    TextField("Optional", value: Binding(get: { weight }, set: { weight = $0; weightEdited = true }),
                              format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($typing).frame(maxWidth: 120)
                    Text(units.weightUnit).foregroundStyle(Midnight.secondary)
                }
                .frame(minHeight: 54)
                Divider().overlay(Midnight.divider)
                HStack {
                    Text("Age").foregroundStyle(Midnight.text)
                    Spacer()
                    Button { typing = false; editingBirthday = true } label: {
                        HStack(spacing: 8) {
                            if let age = BirthdayEditor.age(services, Profile.shared) { Text("\(age)").foregroundStyle(Midnight.secondary) } else { Text("Add birthday") }
                            Image(systemName: "pencil").font(.footnote.weight(.semibold))
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityLabel("Age")
                    .accessibilityValue(BirthdayEditor.age(services, Profile.shared).map { "\($0)" } ?? "Not set")
                }
                .frame(minHeight: 54)
            }
            .padding(.horizontal, 16)
            .background(Midnight.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text("Age sets your heart rate zones.")
                .font(.footnote).foregroundStyle(Midnight.tertiary)
                .sheet(isPresented: $editingBirthday) { BirthdayEditor().presentationDetents([.medium, .large]) }
        }
    }

    private var goals: some View {
        Group {
            title("Set your goals", baseline.steps == nil ? "Good starting points. Change them any time."
                  : "Based on your last 30 days. Change them any time.")
            VStack(spacing: 0) {
                goal("Steps a day", $steps, 2000...30_000, 500, average: baseline.steps.map { "You average \(Fmt.value($0, metric: MetricRegistry.type(.steps)!))" }) {
                    $0.formatted(.number.precision(.fractionLength(0)))
                }
                Divider().overlay(Midnight.divider)
                goal("Exercise a day", $exercise, 5...180, 5, average: baseline.exercise.map { "You average \(Int($0)) min" }) { "\(Int($0)) min" }
                Divider().overlay(Midnight.divider)
                goal("Sleep a night", $sleepHours, 5...11, 0.25, average: baseline.sleep.map { "You average \(Fmt.duration(minutes: $0))" }) {
                    Fmt.duration(minutes: $0 * 60)
                }
            }
            .padding(.horizontal, 16)
            .background(Midnight.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Label("Your streak grows on any day you hit your step goal, hit your exercise goal or log a workout.", systemImage: "flame.fill")
                .font(.footnote).foregroundStyle(Midnight.secondary)
        }
    }

    private func goal(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, average: String?,
                      _ text: @escaping (Double) -> String) -> some View {
        Stepper(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; goalsEdited = true }), in: range, step: step) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline).foregroundStyle(Midnight.secondary)
                Text(text(value.wrappedValue)).font(Midnight.display(24)).foregroundStyle(Midnight.text)
                if let average { Text(average).font(.caption).foregroundStyle(Midnight.secondary) }
            }
        }
        .padding(.vertical, 14)
    }

    private var friends: some View {
        Group {
            title("Compete with friends", "Add friends from the Challenges tab, then invite them to a competition.")
            point("person.2.fill", Midnight.strain, "What they see", "In a competition: your name and one daily total, such as steps. Nothing else from Apple Health.")
            ShareStreakToggle().padding(16).background(Midnight.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text("This is shared through Apple's iCloud. You can turn it off or leave a competition at any time in Account.")
                .font(.footnote).foregroundStyle(Midnight.tertiary)
        }
    }

    private var notifications: some View {
        Group {
            title("Want a push?", "Pick how often you'd like some motivation. Your iPhone asks before we send any.")
            NotificationLevelPicker(selection: $notify)
            Text("Change this, or the times, in Account.").font(.footnote).foregroundStyle(Midnight.tertiary)
        }
    }

    private var building: some View {
        Group {
            title("You're set, \(FriendName.clean(name))", status.isBackfilling
                  ? "We're reading your history now. You can start using the app while it finishes."
                  : "Here's where you're starting from.")
            if status.isBackfilling { BackfillBanner() }
            if baseline.isEmpty {
                point("clock", Midnight.energy, "Your baseline takes about 10 days", "Wear your watch day and night. Scores appear once there's enough to compare against.")
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    fact("Steps", baseline.steps, .steps, Midnight.steps)
                    fact("Exercise", baseline.exercise, .exerciseTime, Midnight.accent)
                    fact("Sleep", baseline.sleep, .sleep, Midnight.sleep)
                    fact("Resting heart rate", baseline.restingHeartRate, .restingHeartRate, Midnight.heart)
                }
                Text("Daily averages over your last 30 days.").font(.footnote).foregroundStyle(Midnight.tertiary)
            }
        }
    }

    @ViewBuilder private func fact(_ name: String, _ v: Double?, _ id: MetricID, _ color: Color) -> some View {
        if let v, let m = MetricRegistry.type(id) {
            MidnightCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(.footnote.weight(.semibold)).foregroundStyle(color)
                    Text(Fmt.value(v, metric: m)).font(Midnight.display(24)).foregroundStyle(Midnight.text).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Saving

    /// Fills answers from Apple Health until the user changes them.
    private func prefill() {
        if !weightEdited, let kg = baseline.weightKg { weight = units.imperial ? kg / 0.45359237 : kg }
        guard !goalsEdited else { return }
        // Keep goals someone set before this version of setup existed.
        let customized = settings.goals != Goal.defaults
        steps = customized ? services.stepGoal : GoalSuggestion.steps(average: baseline.steps)
        exercise = customized ? services.exerciseGoal : GoalSuggestion.exerciseMinutes(average: baseline.exercise)
        sleepHours = settings.preferences.sleepGoalMinutes / 60
    }

    private func saveWeight() async throws {
        guard weightEdited, let weight, weight > 0 else { return }
        let kg = units.toKg(weight)
        guard (20...400).contains(kg) else {
            throw NSError(domain: "Setup", code: 1, userInfo: [NSLocalizedDescriptionKey: "Check your weight. It should be in \(units.weightUnit)."])
        }
        do {
            try await services.writer.log(.bodyMass, value: kg, at: Date())
            await services.didWrite([.bodyMass])
        } catch HealthWriteError.notAuthorized {
            // Weight is optional: carry on if saving to Health is off.
        }
        weightEdited = false
    }

    private func saveGoals() {
        func save(_ id: MetricID, _ target: Double, defaultID: String) {
            var g = settings.goals.first { $0.metric == id && $0.period == .day && $0.direction == .atLeast }
                ?? Goal(id: defaultID, metric: id, target: target)
            g.target = target
            settings.saveGoal(g)
        }
        save(.steps, steps, defaultID: "default.steps")
        save(.exerciseTime, exercise, defaultID: "default.exercise")
        save(.sleep, sleepHours * 60, defaultID: "default.sleep")
        settings.update { $0.sleepGoalMinutes = sleepHours * 60 }
    }
}

/// The user's own last 30 days, for goals and the final setup screen.
@MainActor
@Observable
final class SetupBaseline {
    private(set) var steps: Double?
    private(set) var exercise: Double?
    private(set) var sleep: Double?
    private(set) var restingHeartRate: Double?
    private(set) var weightKg: Double?

    var isEmpty: Bool { steps == nil && exercise == nil && sleep == nil && restingHeartRate == nil }

    func load(services: AppServices) async {
        let today = DayKey.today(services.calendar)
        func average(_ id: MetricID) async -> Double? {
            guard let m = MetricRegistry.type(id) else { return nil }
            // Today isn't over yet, so it would drag the averages down.
            let rows = (try? await services.store.aggregates(id, period: .day, from: today.addingDays(-30), to: today.addingDays(-1))) ?? []
            return Trends.summary(rows, metric: m).average
        }
        steps = await average(.steps)
        exercise = await average(.exerciseTime)
        sleep = await average(.sleep)
        restingHeartRate = await average(.restingHeartRate)
        weightKg = (try? await services.store.latestAggregate(.bodyMass))?.value(for: MetricRegistry.type(.bodyMass)!.dailyStatistic)
    }
}
