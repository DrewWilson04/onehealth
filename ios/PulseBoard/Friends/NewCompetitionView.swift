import SwiftUI
import PulseCore
import PulseKit

/// Create a competition: choose the metric, how someone wins, and the dates,
/// then share the invite link.
struct NewCompetitionView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var metric: ChallengeMetric = .steps
    @State private var rule: ChallengeRules.Aggregation = .total
    @State private var target: Double?
    @State private var startDate = Date()
    @State private var days = 7
    @State private var creating = false
    @State private var created: FriendCompetition?
    @State private var error: String?

    var body: some View {
        Group {
            if let created { InviteView(comp: created) } else { form }
        }
        .navigationTitle(created == nil ? "New Competition" : "Invite Friends")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(created == nil ? "Cancel" : "Done") { dismiss() } }
            if created == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button(creating ? "Creating…" : "Create", action: create).disabled(!canCreate || creating)
                }
            }
        }
        .alert("Couldn't create the competition", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var form: some View {
        Form {
            Section {
                TextField("Name (e.g. December Step Battle)", text: $title)
            }
            Section("Compete on") {
                Picker("Metric", selection: $metric) {
                    ForEach(ChallengeMetric.friendOptions, id: \.self) { m in
                        Label(m.title, systemImage: m.symbol).tag(m)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Picker("How to win", selection: $rule) {
                    ForEach(ChallengeRules.Aggregation.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if rule.needsTarget {
                    HStack {
                        TextField(rule == .raceToTarget ? "Target total" : "Daily goal", value: $target, format: .number)
                            .keyboardType(.decimalPad)
                        Text(metric.unitLabel).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("How someone wins")
            } footer: {
                Text(ruleHelp)
            }
            Section("When") {
                DatePicker("Starts", selection: $startDate, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                Stepper("Lasts \(days) day\(days == 1 ? "" : "s")", value: $days, in: 1...60)
            }
        }
        .onChange(of: metric) { _, _ in target = suggestedTarget }
        .onChange(of: rule) { _, _ in target = suggestedTarget }
        .onAppear { target = suggestedTarget }
    }

    private var ruleHelp: String {
        switch rule {
        case .total: return "Whoever has the biggest total when it ends wins."
        case .dailyAverage: return "Highest average per day wins — fair if someone joins late."
        case .bestDay: return "Whoever has the single biggest day wins."
        case .raceToTarget: return "The first person to reach the target wins, and the competition ends."
        case .daysMeetingGoal: return "Whoever hits the daily goal on the most days wins."
        }
    }

    /// Sensible defaults (display units) per metric and rule.
    private var suggestedTarget: Double? {
        guard rule.needsTarget else { return nil }
        let race = rule == .raceToTarget
        switch metric {
        case .steps: return race ? 100_000 : 10_000
        case .activeMinutes: return race ? 300 : 30
        case .workoutMinutes: return race ? 300 : 30
        case .activeEnergy: return race ? 5_000 : 500
        case .distance: return race ? 50 : 5
        case .flightsClimbed: return race ? 100 : 10
        default: return nil
        }
    }

    private var canCreate: Bool {
        !rule.needsTarget || (target ?? 0) > 0
    }

    private func create() {
        creating = true
        let cal = services.calendar
        let start = DayKey(startDate, calendar: cal)
        let name = title.trimmingCharacters(in: .whitespaces)
        let challenge = Challenge(
            title: name.isEmpty ? "\(metric.title) challenge" : name, kind: .friends, metric: metric,
            start: start, end: start.addingDays(days - 1),
            rules: ChallengeRules(aggregation: rule, target: rule.needsTarget ? target.map(metric.fromDisplay) : nil))
        Task {
            do {
                created = try await services.friends.create(challenge)
                await services.syncFriendScores(force: true)
            } catch {
                self.error = error.localizedDescription
            }
            creating = false
        }
    }
}

/// Share sheet for the invite link.
struct InviteView: View {
    let comp: FriendCompetition

    var body: some View {
        ScrollView { content }
    }

    private var content: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.2.wave.2.fill").font(.system(size: 52)).foregroundStyle(Theme.orange)
            Text(comp.challenge.title).font(.title2.bold()).multilineTextAlignment(.center)
            Text(FriendLeaderboard.ruleDescription(comp.challenge)).foregroundStyle(.secondary)
            if comp.shareURL != nil { InviteFriendsRows(comp: comp) }
            if let url = comp.shareURL {
                ShareLink(item: url, subject: Text(comp.challenge.title),
                          message: Text("Join my \(PulseKitConfig.appName) competition: \(FriendLeaderboard.ruleDescription(comp.challenge))")) {
                    Label("Send invite link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            Text("Friends tap the link on their iPhone. They need \(PulseKitConfig.appName) installed and to be signed in to iCloud.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
    }
}
