import SwiftUI
import PulseCore
import PulseKit

struct PersonLabel: View {
    let person: FriendPerson
    var detail: String?

    var body: some View {
        HStack(spacing: 12) {
            Text(person.name.prefix(1).uppercased()).font(.headline.weight(.heavy)).foregroundStyle(Midnight.text)
                .frame(width: 40, height: 40).background(Midnight.track, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name).font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text).lineLimit(1)
                if let d = detail ?? person.username.map({ "@\($0)" }) {
                    Text(d).font(.caption).foregroundStyle(Midnight.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Runs one change at a time and shows what went wrong.
private struct FriendAction: ViewModifier {
    @Binding var error: String?
    func body(content: Content) -> some View {
        content.alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }
}

/// Someone who could be added, with the right button for where things stand.
struct AddPersonRow: View {
    let person: FriendPerson
    @Environment(AppServices.self) private var services
    @State private var working = false
    @State private var error: String?

    var body: some View {
        let book = services.people.book
        HStack {
            PersonLabel(person: person)
            if book.friends.contains(where: { $0.id == person.id }) {
                Text("Friends").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.improving)
            } else if book.sent.contains(where: { $0.id == person.id }) {
                Text("Requested").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.secondary)
            } else {
                Button(working ? "Wait…" : book.requests.contains { $0.id == person.id } ? "Accept" : "Add") {
                    working = true
                    Task {
                        do {
                            // Fetches their current entry, and checks they use friends.
                            try await services.people.add(try await services.people.person(person.id))
                        } catch { self.error = error.localizedDescription }
                        working = false
                    }
                }
                .buttonStyle(PillButtonStyle(filled: true)).disabled(working)
            }
        }
        .modifier(FriendAction(error: $error))
    }
}

/// "Friends" on Challenges: invitations, requests, then the list.
struct FriendsSection: View {
    @Environment(AppServices.self) private var services
    @State private var adding = false
    @State private var working = false
    @State private var error: String?

    private var people: FriendDirectory { services.people }

    var body: some View {
        CollapsibleSection("Friends", key: "people") {
            Button("Add friends") { adding = true }.font(.subheadline.weight(.semibold))
        } content: {
            ForEach(people.invites) { i in
                ask(PersonLabel(person: i.from, detail: "Invited you to \(i.invitation.title). \(i.invitation.rule)."), yes: "Join") {
                    try await people.join(i)
                    await services.syncFriendScores(force: true)
                } no: { try await people.dismiss(i) }
            }
            ForEach(people.book.requests) { p in
                ask(PersonLabel(person: p, detail: p.username.map { "@\($0) wants to be friends" } ?? "Wants to be friends"), yes: "Accept") {
                    try await people.add(p)
                } no: { try await people.decline(p) }
                .contextMenu { PersonMenu(person: p, error: $error, removes: nil) }
            }
            MidnightCard {
                if people.book.friends.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Add your friends").font(.headline).foregroundStyle(Midnight.text)
                        Text("Use a link, a QR code, a username or a 5-digit code. Then invite them to competitions in one tap.")
                            .font(.subheadline).foregroundStyle(Midnight.secondary)
                        Button("Add friends") { adding = true }.buttonStyle(PillButtonStyle(filled: true))
                        if !people.book.sent.isEmpty || !people.blocked.isEmpty { all("See requests you sent") }
                    }
                } else {
                    VStack(spacing: 14) {
                        ForEach(people.book.friends.prefix(5)) { PersonLabel(person: $0) }
                        Divider().overlay(Midnight.divider)
                        all("Manage friends")
                    }
                }
            }
            if let e = people.lastError {
                Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Midnight.declining)
            }
        }
        .sheet(isPresented: $adding) { AddFriendView() }
        .modifier(FriendAction(error: $error))
    }

    private func all(_ title: String) -> some View {
        NavigationLink { FriendsListView() } label: {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Midnight.secondary).frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func ask(_ label: PersonLabel, yes: String, _ accept: @escaping () async throws -> Void, no: @escaping () async throws -> Void) -> some View {
        MidnightCard {
            VStack(alignment: .leading, spacing: 12) {
                label
                HStack(spacing: 10) {
                    Button(yes) { run(accept) }.buttonStyle(PillButtonStyle(filled: true))
                    Button("Not now") { run(no) }.buttonStyle(PillButtonStyle())
                }
                .disabled(working)
            }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        Task {
            do { try await action() } catch { self.error = error.localizedDescription }
            working = false
        }
    }
}

/// Friends, requests I sent and people I blocked.
struct FriendsListView: View {
    @Environment(AppServices.self) private var services
    @State private var adding = false
    @State private var error: String?

    private var people: FriendDirectory { services.people }

    var body: some View {
        List {
            Section {
                if people.book.friends.isEmpty { Text("No friends yet.").foregroundStyle(.secondary) }
                ForEach(people.book.friends) { p in row(p, removes: "Remove friend") }
            } footer: { Text("People you remove or block aren't told. You both stay in competitions you've already joined.") }
            if !people.book.sent.isEmpty {
                Section("Waiting for them to accept") { ForEach(people.book.sent) { p in row(p, removes: "Cancel request") } }
            }
            if !people.blocked.isEmpty {
                Section("Blocked") {
                    ForEach(people.blocked) { p in
                        HStack {
                            PersonLabel(person: p)
                            Button("Unblock") {
                                Task { do { try await people.unblock(p) } catch { self.error = error.localizedDescription } }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Add friends", systemImage: "person.badge.plus") { adding = true } }
        .toolbar(.visible, for: .navigationBar)
        .refreshable { await services.refreshFriends() }
        .sheet(isPresented: $adding) { AddFriendView() }
        .modifier(FriendAction(error: $error))
    }

    private func row(_ p: FriendPerson, removes: String) -> some View {
        HStack {
            PersonLabel(person: p)
            Menu { PersonMenu(person: p, error: $error, removes: removes) } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Options for \(p.name)")
        }
    }
}

private struct PersonMenu: View {
    let person: FriendPerson
    @Binding var error: String?
    /// Title of the remove button, or nil to leave it out.
    let removes: String?
    @Environment(AppServices.self) private var services

    var body: some View {
        if let removes { Button(removes, systemImage: "person.badge.minus") { remove(block: false) } }
        Button("Block", systemImage: "hand.raised", role: .destructive) { remove(block: true) }
        if let url = ReportName.url(person.name) { Link(destination: url) { Label("Report name", systemImage: "flag") } }
    }

    private func remove(block: Bool) {
        Task { do { try await services.people.remove(person, block: block) } catch { self.error = error.localizedDescription } }
    }
}

/// Friends with an Invite button, for a competition.
struct InviteFriendsRows: View {
    let comp: FriendCompetition
    @Environment(AppServices.self) private var services
    @State private var working: String?
    @State private var error: String?

    var body: some View {
        let joined = Set(comp.scores.map(\.participantID))
        ForEach(services.people.book.friends) { p in
            HStack {
                PersonLabel(person: p)
                if joined.contains(p.id) {
                    Text("Joined").font(.subheadline).foregroundStyle(Midnight.improving)
                } else if services.people.hasInvited(p, to: comp) {
                    Text("Invited").font(.subheadline).foregroundStyle(Midnight.secondary)
                } else {
                    Button(working == p.id ? "Wait…" : "Invite") {
                        working = p.id
                        Task {
                            do { try await services.people.invite(p, to: comp) } catch { self.error = error.localizedDescription }
                            working = nil
                        }
                    }
                    .buttonStyle(PillButtonStyle(filled: true)).disabled(working != nil)
                }
            }
        }
        .modifier(FriendAction(error: $error))
    }
}

enum ReportName {
    /// An email about an offensive name, if a support address is set.
    static func url(_ name: String) -> URL? {
        guard let email = Bundle.main.object(forInfoDictionaryKey: "PBSupportEmail") as? String, email.contains("@") else { return nil }
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = email
        c.queryItems = [URLQueryItem(name: "subject", value: "Report a name in \(PulseKitConfig.appName)"),
                        URLQueryItem(name: "body", value: "Name shown: \(name)")]
        return c.url
    }
}
