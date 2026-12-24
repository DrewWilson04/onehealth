import SwiftUI
import PulseCore
import PulseKit

/// Challenges: your streak, the app's own challenges, your goals, then
/// competitions with friends. Each section folds away. Invites
/// are iCloud share links; only one number per day per competition is shared,
/// plus your streak if you turned that on.
struct ChallengesView: View {
    @Environment(AppServices.self) private var services
    @Environment(IngestionStatus.self) private var status
    @Environment(SettingsStore.self) private var settings
    @State private var goals = GoalsModel()
    @State private var app = AppChallengesModel()
    @State private var gym = GymStore.shared
    @State private var creating = false
    @State private var naming = false

    private var friends: FriendsService { services.friends }
    private var today: DayKey { DayKey.today(services.calendar) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ScreenTitle(title: "Challenges") {
                    if friends.status == .available {
                        Button { startCreating() } label: { Label("New", systemImage: "plus") }.buttonStyle(PillButtonStyle(filled: true))
                    }
                }
                StreakCard(streak: services.consistency)
                CollapsibleSection("\(PulseKitConfig.appName) challenges", key: "app") { AppChallengesSection(model: app, today: today) }
                goalList
                if friends.status == .available { FriendsSection() }
                friendList
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .midnightScreen()
        .loadWhenActive("\(status.dataRevision)-\(settings.revision)-\(gym.revision)") {
            await goals.load(services: services)
            await app.load(services: services)
            if services.consistency == nil { await services.refreshConsistency() }
        }
        .task { await syncFriends() }
        .refreshable { await syncFriends() }
        .sheet(isPresented: $creating) { NavigationStack { NewCompetitionView() } }
        .nameEditor(isPresented: $naming) { creating = true }
    }

    private func startCreating() {
        if friends.hasName { creating = true } else { naming = true }
    }

    private func syncFriends() async {
        await services.refreshFriends()
        await services.syncFriendScores(force: true)
        await services.refreshConsistency()
    }

    // MARK: Goals

    private var goalList: some View {
        CollapsibleSection("Your goals", key: "goals") {
            NavigationLink("Edit") { GoalsView() }.font(.subheadline.weight(.semibold))
        } content: {
            MidnightCard(padding: 0) {
                VStack(spacing: 0) {
                    if goals.rows.isEmpty {
                        Text("Set a goal to track it here.").font(.subheadline).foregroundStyle(Midnight.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                    ForEach(goals.rows) { row in
                        if row.id != goals.rows.first?.id { Divider().overlay(Midnight.divider).padding(.horizontal, 16) }
                        goal(row)
                    }
                }
            }
        }
    }

    private func goal(_ row: GoalsModel.Row) -> some View {
        // "Stay under" isn't done until the day is, so it shows the running total.
        let under = row.goal.direction == .atMost
        let met = !under && row.streak.metCurrentPeriod
        let over = under && (row.streak.currentValue ?? 0) > row.goal.target
        let progress = under ? (row.streak.currentValue ?? 0) / max(1, row.goal.target) : row.streak.progress
        let color = GlanceTile.allCases.first { $0.metric == row.metric.id }?.color ?? (row.metric.id == .sleep ? Midnight.sleep : Midnight.accent)
        let period = row.goal.period == .week ? "week" : "day"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(row.metric.displayName) · \(under ? "under " : "")\(Fmt.value(row.goal.target, metric: row.metric)) a \(period)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                Spacer()
                Text(met ? "Done" : Fmt.value(row.streak.currentValue, metric: row.metric))
                    .font(.subheadline.weight(.bold)).foregroundStyle(met ? Midnight.improving : over ? Midnight.declining : Midnight.text)
            }
            ProgressBar(progress: progress, color: over ? Midnight.declining : color)
            if row.streak.current > 0 {
                Text("\(row.streak.current) \(period)\(row.streak.current == 1 ? "" : "s") in a row").font(.footnote).foregroundStyle(Midnight.secondary)
            }
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    // MARK: Friends

    private var friendList: some View {
        CollapsibleSection("Competitions", key: "friends") {
            switch friends.status {
            case .checking:
                MidnightCard { ProgressView("Checking iCloud…").frame(maxWidth: .infinity) }
            case .noAccount:
                message("Sign in to iCloud", "Competitions use your iCloud account to share scores. Sign in from the Settings app, then come back.")
            case .restricted:
                message("iCloud is restricted", "Competitions aren't available on this device.")
            case .unavailable(let why):
                message("Not available right now", why)
            case .available:
                if friends.competitions.isEmpty && !friends.isLoading { empty }
                ForEach(sorted) { c in
                    NavigationLink { CompetitionDetailView(competitionID: c.id) } label: { CompetitionCard(comp: c) }.buttonStyle(.plain)
                }
                if friends.isLoading && friends.competitions.isEmpty { ProgressView().frame(maxWidth: .infinity) }
            }
            if let e = friends.lastError {
                Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Midnight.declining)
            }
            Text("People in a competition see your name, one daily total for its metric, and your streak if you share it. Entries you type in don't count.")
                .font(.caption).foregroundStyle(Midnight.tertiary)
        }
    }

    private var empty: some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Challenge a friend").font(.headline).foregroundStyle(Midnight.text)
                Text("Pick steps, exercise minutes, calories, distance or flights, choose how someone wins, and send an invite link.")
                    .font(.subheadline).foregroundStyle(Midnight.secondary)
                Button("Start a competition") { startCreating() }.buttonStyle(PillButtonStyle(filled: true))
            }
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).foregroundStyle(Midnight.text)
                Text(detail).font(.subheadline).foregroundStyle(Midnight.secondary)
            }
        }
    }

    /// Running ones first, finished ones after.
    private var sorted: [FriendCompetition] {
        let done = Set(friends.competitions.filter { c in
            FriendLeaderboard.isFinished(c.challenge, standings: friends.standings(c, today: today), today: today)
        }.map(\.id))
        return friends.competitions.filter { !done.contains($0.id) } + friends.competitions.filter { done.contains($0.id) }
    }
}

/// A competition with its top three (and you, if you're further down).
struct CompetitionCard: View {
    let comp: FriendCompetition
    @Environment(AppServices.self) private var services

    var body: some View {
        let today = DayKey.today(services.calendar)
        let all = services.friends.standings(comp, today: today)
        let shown = Array(all.prefix(3)) + all.dropFirst(3).filter(\.isMe)
        let winners = FriendLeaderboard.winners(comp.challenge, standings: all, today: today)
        MidnightCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(comp.challenge.title).font(.headline).foregroundStyle(Midnight.text)
                        Text(FriendLeaderboard.ruleDescription(comp.challenge)).font(.footnote).foregroundStyle(Midnight.secondary)
                    }
                    Spacer()
                    let won = winners.contains(where: \.isMe)
                    Text(won ? "You won" : pill(today, finished: !winners.isEmpty))
                        .font(.caption.weight(.bold)).foregroundStyle(won ? Midnight.background : Midnight.text)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(won ? Midnight.accent : Midnight.raised, in: Capsule())
                }
                if all.isEmpty { Text("No scores yet.").font(.footnote).foregroundStyle(Midnight.secondary) }
                ForEach(shown) { s in row(s, top: all.first?.score ?? 0) }
                if all.count <= 1 { Text("Waiting for friends to join.").font(.footnote).foregroundStyle(Midnight.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ s: FriendStanding, top: Double) -> some View {
        HStack(spacing: 12) {
            Text("\(s.rank)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(Midnight.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(s.shownName).font(.subheadline.weight(s.isMe ? .bold : .medium)).foregroundStyle(Midnight.text).lineLimit(1)
                    if let d = comp.streak(of: s.participantID), d > 0 {
                        Label("\(d)", systemImage: "flame.fill").font(.caption.weight(.semibold)).foregroundStyle(Midnight.energy)
                            .accessibilityLabel("\(d) day streak")
                    }
                    Spacer()
                    Text(CompetitionFormat.value(s.score, comp.challenge)).font(.subheadline.monospacedDigit()).foregroundStyle(Midnight.text)
                }
                ProgressBar(progress: s.progress ?? (top > 0 ? s.score / top : 0), color: s.isMe ? Midnight.accent : Midnight.tertiary, height: 5)
            }
        }
    }

    private func pill(_ today: DayKey, finished: Bool) -> String {
        let c = comp.challenge
        if finished || today > c.end { return "Finished" }
        if today < c.start { return "Starts \(Fmt.day(c.start))" }
        let left = DayKey.daysBetween(today, c.end)
        return left == 0 ? "Last day" : "\(left) \(left == 1 ? "day" : "days") left"
    }
}

extension FriendStanding {
    /// "You", their name, or a stand-in if the user hid that person's name.
    @MainActor var shownName: String {
        if isMe { return "You" }
        return Profile.shared.hiddenPeople.contains(participantID) ? "Hidden name" : displayName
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

// MARK: Name

enum FriendName {
    /// One line, 30 characters at most.
    static func clean(_ s: String) -> String {
        let line = s.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return String(line.prefix(30))
    }
}

private struct NameEditor: ViewModifier {
    @Binding var isPresented: Bool
    var onSaved: () -> Void
    @Environment(AppServices.self) private var services
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, shown in if shown { name = services.friends.displayName } }
            .alert("Your name", isPresented: $isPresented) {
                TextField("Name", text: $name).textContentType(.givenName)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let n = FriendName.clean(name)
                    guard !n.isEmpty else { return }
                    services.friends.displayName = n
                    onSaved()
                    Task {
                        await services.syncFriendScores(force: true)
                        await services.people.refresh()
                    }
                }
            } message: { Text("Friends see this on leaderboards.") }
    }
}

extension View {
    func nameEditor(isPresented: Binding<Bool>, onSaved: @escaping () -> Void = {}) -> some View {
        modifier(NameEditor(isPresented: isPresented, onSaved: onSaved))
    }
}
