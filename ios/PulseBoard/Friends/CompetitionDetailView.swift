import SwiftUI
import PulseCore
import PulseKit

struct CompetitionDetailView: View {
    let competitionID: String
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLeave = false
    @State private var error: String?

    private var comp: FriendCompetition? { services.friends.competitions.first { $0.id == competitionID } }

    var body: some View {
        Group {
            if let comp { detail(comp) } else { ContentUnavailableView("Competition ended", systemImage: "trophy") }
        }
        .refreshable {
            await services.friends.refresh()
            await services.syncFriendScores(force: true)
        }
    }

    private func detail(_ comp: FriendCompetition) -> some View {
        let today = DayKey.today(services.calendar)
        let c = comp.challenge
        let st = services.friends.standings(comp, today: today)
        let winners = FriendLeaderboard.winners(c, standings: st, today: today)
        return List {
            Section {
                Label(FriendLeaderboard.ruleDescription(c), systemImage: c.metric.symbol).font(.headline)
                Text(CompetitionFormat.dates(c, today: today)).font(.subheadline).foregroundStyle(.secondary)
                if !winners.isEmpty {
                    Label(winners.count == 1 ? "\(winners[0].shownName) won!"
                                             : "Tie: \(winners.map(\.shownName).joined(separator: ", "))",
                          systemImage: "trophy.fill")
                        .font(.title3.bold()).foregroundStyle(Theme.orange)
                }
            }

            Section {
                if st.isEmpty {
                    Text("No scores yet. They appear as everyone's devices sync.").foregroundStyle(.secondary)
                }
                ForEach(st) { s in StandingRow(standing: s, challenge: c, streak: comp.streak(of: s.participantID)) }
                if st.count <= 1 {
                    Text("Waiting for friends to join — send them the invite link.").font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Leaderboard")
            } footer: {
                Text("Scores update when each person's phone syncs. Entries typed in by hand don't count. Touch and hold a person to hide or report their name.")
            }

            if let url = comp.shareURL {
                Section {
                    ShareLink(item: url, subject: Text(c.title),
                              message: Text("Join my \(PulseKitConfig.appName) competition: \(FriendLeaderboard.ruleDescription(c))")) {
                        Label("Invite friends", systemImage: "person.badge.plus")
                    }
                }
            }

            Section {
                Button(comp.isOwner ? "End competition for everyone" : "Leave competition", role: .destructive) { confirmLeave = true }
            }
        }
        .navigationTitle(c.title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(comp.isOwner ? "End this competition for everyone?" : "Leave this competition?",
                            isPresented: $confirmLeave, titleVisibility: .visible) {
            Button(comp.isOwner ? "End competition" : "Leave", role: .destructive) {
                Task {
                    do { try await services.friends.leave(comp); dismiss() } catch { self.error = error.localizedDescription }
                }
            }
        } message: {
            Text(comp.isOwner ? "Everyone's scores for it are deleted." : "Your name, scores and streak are removed from it.")
        }
        .alert("Something went wrong", isPresented: .constant(error != nil)) { Button("OK") { error = nil } } message: { Text(error ?? "") }
    }
}

private struct StandingRow: View {
    let standing: FriendStanding
    let challenge: Challenge
    var streak: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(standing.rank)").font(.headline.monospacedDigit()).frame(width: 28, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(standing.shownName).fontWeight(standing.isMe ? .bold : .regular)
                    if let streak, streak > 0 { StreakLabel(days: streak) }
                }
                if standing.rank == 1 { Image(systemName: "crown.fill").foregroundStyle(Theme.orange).accessibilityLabel("Leader") }
                Spacer()
                Text(CompetitionFormat.value(standing.score, challenge)).monospacedDigit()
            }
            if let p = standing.progress {
                ProgressView(value: p).tint(standing.isMe ? Theme.orange : Theme.blue)
            }
            if let d = standing.reachedOn {
                Text("Reached the target \(Fmt.day(d))").font(.caption).foregroundStyle(Theme.bluishGreen)
            }
        }
        .contextMenu { if !standing.isMe { NameActions(standing: standing) } }
        .listRowBackground(standing.isMe ? Theme.orange.opacity(0.12) : nil)
        .accessibilityElement(children: .combine)
    }
}

/// Hide a name on this device, or report it by email if a contact is set.
private struct NameActions: View {
    let standing: FriendStanding

    var body: some View {
        let hidden = Profile.shared.hiddenPeople.contains(standing.participantID)
        Button(hidden ? "Show name" : "Hide name", systemImage: hidden ? "eye" : "eye.slash") {
            if hidden { Profile.shared.hiddenPeople.remove(standing.participantID) } else { Profile.shared.hiddenPeople.insert(standing.participantID) }
        }
        if let url = reportURL { Link(destination: url) { Label("Report name", systemImage: "flag") } }
    }

    private var reportURL: URL? {
        guard let email = Bundle.main.object(forInfoDictionaryKey: "PBSupportEmail") as? String, email.contains("@") else { return nil }
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = email
        c.queryItems = [URLQueryItem(name: "subject", value: "Report a name in \(PulseKitConfig.appName)"),
                        URLQueryItem(name: "body", value: "Name shown: \(standing.displayName)")]
        return c.url
    }
}
