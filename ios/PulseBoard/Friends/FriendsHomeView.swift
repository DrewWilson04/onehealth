import SwiftUI
import PulseCore
import PulseKit

/// Friends tab: compete with friends on steps, exercise minutes, workout time,
/// active calories, distance or flights. Invites are iCloud share links; only
/// one number per day per competition is shared.
struct FriendsHomeView: View {
    @Environment(AppServices.self) private var services
    @State private var creating = false
    @State private var editingName = false

    private var friends: FriendsService { services.friends }

    var body: some View {
        content
            .navigationTitle("Friends")
            .toolbar {
                if friends.status == .available {
                    Button { creating = true } label: { Label("New competition", systemImage: "plus") }
                        .disabled(!friends.hasName)
                }
            }
            .sheet(isPresented: $creating) { NavigationStack { NewCompetitionView() } }
            .task {
                await friends.refresh()
                await services.syncFriendScores(force: true)
            }
            .refreshable {
                await friends.refresh()
                await services.syncFriendScores(force: true)
            }
            .alert("You joined \(friends.justJoined ?? "")", isPresented: Binding(get: { friends.justJoined != nil },
                                                                              set: { if !$0 { friends.justJoined = nil } })) {
                Button("OK") { friends.justJoined = nil }
            } message: {
                Text("Your daily score will appear on the leaderboard as your iPhone and Watch sync.")
            }
    }

    @ViewBuilder private var content: some View {
        switch friends.status {
        case .checking:
            ProgressView("Checking iCloud…")
        case .noAccount:
            ContentUnavailableView("Sign in to iCloud", systemImage: "icloud.slash",
                                   description: Text("Friend competitions use your iCloud account to share scores. Sign in under Settings → your name, then come back."))
        case .restricted:
            ContentUnavailableView("iCloud is restricted", systemImage: "lock.icloud",
                                   description: Text("iCloud is restricted on this device, so competitions aren't available."))
        case .unavailable(let why):
            ContentUnavailableView("Not available right now", systemImage: "exclamationmark.icloud", description: Text(why))
        case .available:
            list
        }
    }

    private var list: some View {
        let today = DayKey.today(services.calendar)
        let active = friends.competitions.filter { !finished($0, today) }
        let past = friends.competitions.filter { finished($0, today) }
        return List {
            Section {
                if friends.hasName && !editingName {
                    LabeledContent("Your name", value: friends.displayName)
                    Button("Change name") { editingName = true }
                } else {
                    NameField(onDone: { editingName = false })
                }
            } footer: {
                Text("This is the name friends see on leaderboards.")
            }

            if friends.competitions.isEmpty && !friends.isLoading {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Compete with friends", systemImage: "trophy.fill").font(.headline).foregroundStyle(Theme.orange)
                        Text("Pick steps, exercise minutes, workout time, active calories, distance or flights, choose how someone wins, and send an invite link.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Start a competition") { creating = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(!friends.hasName)
                    }
                    .padding(.vertical, 4)
                }
            }
            if !active.isEmpty {
                Section("Active") {
                    ForEach(active) { c in
                        NavigationLink { CompetitionDetailView(competitionID: c.id) } label: { CompetitionRow(comp: c) }
                    }
                }
            }
            if !past.isEmpty {
                Section("Finished") {
                    ForEach(past) { c in
                        NavigationLink { CompetitionDetailView(competitionID: c.id) } label: { CompetitionRow(comp: c) }
                    }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Only your daily total for each competition's metric is shared with the people in it — never your health data. Manual entries don't count. Friends join by tapping your invite link on an iPhone with \(PulseKitConfig.appName) installed and signed in to iCloud.")
            }
            if let e = friends.lastError {
                Section { Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.vermillion) }
            }
        }
        .overlay { if friends.isLoading && friends.competitions.isEmpty { ProgressView() } }
    }

    private func finished(_ c: FriendCompetition, _ today: DayKey) -> Bool {
        FriendLeaderboard.isFinished(c.challenge, standings: friends.standings(c, today: today), today: today)
    }
}

private struct NameField: View {
    @Environment(AppServices.self) private var services
    @State private var name = ""
    var onDone: () -> Void
    var body: some View {
        HStack {
            TextField("Your name (shown to friends)", text: $name)
                .textContentType(.givenName)
                .submitLabel(.done)
                .onSubmit(save)
            Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .onAppear { name = services.friends.displayName }
    }
    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        services.friends.displayName = String(n.prefix(30))
        onDone()
        Task { await services.syncFriendScores(force: true) }
    }
}

struct CompetitionRow: View {
    let comp: FriendCompetition
    @Environment(AppServices.self) private var services

    var body: some View {
        let today = DayKey.today(services.calendar)
        let st = services.friends.standings(comp, today: today)
        let me = st.first(where: \.isMe)
        HStack(spacing: 12) {
            Image(systemName: comp.challenge.metric.symbol).font(.title3).foregroundStyle(Theme.orange).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(comp.challenge.title).font(.headline)
                Text(FriendLeaderboard.ruleDescription(comp.challenge)).font(.caption).foregroundStyle(.secondary)
                Text(CompetitionFormat.dates(comp.challenge, today: today)).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            if let me, st.count > 1 {
                VStack(alignment: .trailing) {
                    Text("#\(me.rank)").font(.headline.monospacedDigit())
                    Text("of \(st.count)").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum CompetitionFormat {
    static func value(_ v: Double, _ c: Challenge) -> String {
        switch c.rules.aggregation {
        case .daysMeetingGoal: return "\(Int(v)) day\(Int(v) == 1 ? "" : "s")"
        default:
            let d = c.metric.toDisplay(v)
            let n = c.metric == .distance ? d.formatted(.number.precision(.fractionLength(1)))
                : d.formatted(.number.precision(.fractionLength(0)))
            return "\(n) \(c.metric.unitLabel)"
        }
    }

    static func dates(_ c: Challenge, today: DayKey) -> String {
        let range = "\(Fmt.day(c.start)) – \(Fmt.day(c.end))"
        if today < c.start { return "Starts \(Fmt.day(c.start))" }
        if today > c.end { return "Ended \(Fmt.day(c.end))" }
        let left = DayKey.daysBetween(today, c.end)
        return left == 0 ? "\(range) · last day" : "\(range) · \(left) day\(left == 1 ? "" : "s") left"
    }
}
