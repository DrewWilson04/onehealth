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
                    Label(winners.count == 1 ? "\(winners[0].isMe ? "You" : winners[0].displayName) won!"
                                             : "Tie: \(winners.map { $0.isMe ? "You" : $0.displayName }.joined(separator: ", "))",
                          systemImage: "trophy.fill")
                        .font(.title3.bold()).foregroundStyle(Theme.orange)
                }
            }

            Section {
                if st.isEmpty {
                    Text("No scores yet. They appear as everyone's devices sync.").foregroundStyle(.secondary)
                }
                ForEach(st) { s in StandingRow(standing: s, challenge: c) }
                if st.count <= 1 {
                    Text("Waiting for friends to join — send them the invite link.").font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Leaderboard")
            } footer: {
                Text("Scores update when each person's phone syncs. Manual entries don't count.")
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
            Text(comp.isOwner ? "Everyone's scores for it are deleted." : "Your scores are removed from your devices; others may still see past results.")
        }
        .alert("Something went wrong", isPresented: .constant(error != nil)) { Button("OK") { error = nil } } message: { Text(error ?? "") }
    }
}

private struct StandingRow: View {
    let standing: FriendStanding
    let challenge: Challenge

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(standing.rank)").font(.headline.monospacedDigit()).frame(width: 28, alignment: .leading)
                Text(standing.isMe ? "You" : standing.displayName).fontWeight(standing.isMe ? .bold : .regular)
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
        .listRowBackground(standing.isMe ? Theme.orange.opacity(0.12) : nil)
        .accessibilityElement(children: .combine)
    }
}
