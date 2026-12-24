import SwiftUI
import CoreImage.CIFilterBuiltins
import PulseCore
import PulseKit

/// Every way to add someone: their username or code, or your own link, QR code
/// or 5-digit code for them to use. Each one sends a request to accept.
struct AddFriendView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var found: FriendPerson?
    @State private var busy = false
    @State private var error: String?
    @State private var editingUsername = false

    private var people: FriendDirectory { services.people }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    switch services.friends.status {
                    case .checking: ProgressView("Checking iCloud…").frame(maxWidth: .infinity).padding(.top, 40)
                    case .available:
                        if people.isOn == true { ways } else if people.isOn == false { TurnOnFriends() } else if let e = people.lastError {
                            note(e)
                        } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                    default: note("Friends use your iCloud account. Sign in from the Settings app, then come back.")
                    }
                }
                .padding(20)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Add friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheet(isPresented: $editingUsername) { UsernameEditor().presentationDetents([.medium]) }
        .task {
            if people.isOn == nil { await services.refreshFriends() }
            await lookUpOpenedLink()
        }
        .onChange(of: people.openedLink) { Task { await lookUpOpenedLink() } }
        .onChange(of: people.isOn) { Task { await lookUpOpenedLink() } }
    }

    private func note(_ s: String) -> some View {
        MidnightCard { Text(s).font(.subheadline).foregroundStyle(Midnight.secondary) }
    }

    @ViewBuilder private var ways: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Find a friend")
            HStack(spacing: 10) {
                TextField("Username or 5-digit code", text: $typed)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                    .onSubmit(find)
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button("Find", action: find).buttonStyle(PillButtonStyle(filled: true)).disabled(busy || typed.isEmpty)
            }
            if busy { ProgressView().frame(maxWidth: .infinity) }
            if let error { Text(error).font(.footnote).foregroundStyle(Midnight.declining) }
            if let found { MidnightCard { AddPersonRow(person: found) } }
        }

        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Let them add you", subtitle: "You'll get a request to accept.")
            MidnightCard {
                VStack(spacing: 16) {
                    if let url = people.shareURL {
                        if let qr = Self.qrCode(url) {
                            Image(uiImage: qr).interpolation(.none).resizable().scaledToFit().frame(width: 180, height: 180)
                                .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .accessibilityLabel("Your friend QR code")
                            Text("They point their iPhone camera at this.").font(.footnote).foregroundStyle(Midnight.secondary)
                        }
                        ShareLink(item: url, subject: Text("Add me on \(PulseKitConfig.appName)"), message: Text("Add me as a friend on \(PulseKitConfig.appName).")) {
                            Label("Send my link", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    } else {
                        Text("Your link isn't ready yet. Close this and open it again in a moment.").font(.footnote).foregroundStyle(Midnight.secondary)
                    }
                    Divider().overlay(Midnight.divider)
                    FriendCodeRow()
                    Divider().overlay(Midnight.divider)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Username").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                            Text(people.username.map { "@\($0)" } ?? "None yet").font(.subheadline).foregroundStyle(Midnight.secondary)
                        }
                        Spacer()
                        Button(people.username == nil ? "Choose" : "Change") { editingUsername = true }.buttonStyle(PillButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }

        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("From your competitions")
                MidnightCard {
                    VStack(spacing: 14) { ForEach(suggestions) { AddPersonRow(person: $0) } }
                }
            }
        }
    }

    /// People I've competed with who aren't friends or blocked.
    private var suggestions: [FriendPerson] {
        let known = Set((people.book.friends + people.book.requests + people.blocked).map(\.id) + [services.friends.myID ?? ""])
            .union(Profile.shared.hiddenPeople)
        var seen: [String: FriendScore] = [:]
        for s in services.friends.competitions.flatMap(\.scores) where !known.contains(s.participantID) {
            if let e = seen[s.participantID], e.updatedAt >= s.updatedAt { continue }
            seen[s.participantID] = s
        }
        return seen.values.map { FriendPerson(id: $0.participantID, name: $0.displayName) }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    private func find() {
        let text = typed
        look { try await people.find(text) }
    }

    private func lookUpOpenedLink() async {
        guard people.isOn == true, let id = people.openedLink else { return }
        people.openedLink = nil
        look { try await people.person(id) }
    }

    private func look(_ get: @escaping () async throws -> FriendPerson) {
        guard !busy else { return }
        busy = true
        found = nil
        error = nil
        Task {
            do { found = try await get() } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    static func qrCode(_ url: URL) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(url.absoluteString.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Explains what others can see, then creates the user's entry.
private struct TurnOnFriends: View {
    @Environment(AppServices.self) private var services
    @State private var name = ""
    @State private var username = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeader("Turn on friends", subtitle: "Choose how friends find you.")
            field("Your name", $name).textContentType(.givenName)
            VStack(alignment: .leading, spacing: 6) {
                field("Username (optional)", $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("Letters, numbers and underscores. You can add one later.").font(.caption).foregroundStyle(Midnight.secondary)
            }
            MidnightCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Your name and username are stored in the app's shared iCloud area, where other people can look them up.", systemImage: "person.2.fill")
                    Label("Who you've added is stored there too, so both of you see it.", systemImage: "link")
                    Label("No health data goes there. Friends see scores only in competitions you both join.", systemImage: "heart.slash.fill")
                }
                .font(.footnote).foregroundStyle(Midnight.secondary)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Midnight.declining) }
            Button(working ? "Turning on…" : "Turn on friends", action: turnOn).buttonStyle(PrimaryButtonStyle())
                .disabled(working || FriendName.clean(name).isEmpty)
        }
        .onAppear { name = services.friends.displayName }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text).padding(.horizontal, 14).frame(minHeight: 48)
            .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func turnOn() {
        let wanted = Username.clean(username)
        if !wanted.isEmpty, let p = Username.problem(wanted) { error = p; return }
        working = true
        error = nil
        services.friends.displayName = FriendName.clean(name)
        Task {
            do { try await services.people.turnOn(username: wanted) } catch { self.error = error.localizedDescription }
            working = false
        }
    }
}

private struct FriendCodeRow: View {
    @Environment(AppServices.self) private var services
    @State private var working = false
    @State private var error: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let code = services.people.code.flatMap { $0.expires > t.date ? $0 : nil }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("5-digit code").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                    if let code {
                        Text(code.text).font(Midnight.display(30).monospacedDigit()).tracking(4).foregroundStyle(Midnight.accent)
                            .accessibilityLabel(code.text.map(String.init).joined(separator: " "))
                        Text("Works for \(Self.left(code.expires.timeIntervalSince(t.date)))").font(.caption.monospacedDigit()).foregroundStyle(Midnight.secondary)
                    } else {
                        Text(error ?? "Works for 10 minutes. Good for saying out loud.").font(.caption)
                            .foregroundStyle(error == nil ? Midnight.secondary : Midnight.declining)
                    }
                }
                Spacer()
                Button(working ? "Wait…" : code == nil ? "Get a code" : "New code", action: make).buttonStyle(PillButtonStyle()).disabled(working)
            }
        }
    }

    private static func left(_ s: TimeInterval) -> String {
        let n = max(0, Int(s.rounded(.up)))
        return "\(n / 60):\(n % 60 < 10 ? "0" : "")\(n % 60)"
    }

    private func make() {
        working = true
        error = nil
        Task {
            do { try await services.people.makeCode() } catch { self.error = error.localizedDescription }
            working = false
        }
    }
}

private struct UsernameEditor: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Username", text: $text).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(error ?? "3 to 20 letters, numbers or underscores. Changing it frees up your old one.").font(.footnote)
                    .foregroundStyle(error == nil ? Midnight.secondary : Midnight.declining)
                Button(saving ? "Saving…" : "Save", action: save).buttonStyle(PrimaryButtonStyle()).disabled(saving || text.isEmpty)
                Spacer()
            }
            .padding(20)
            .background(Midnight.sheet.ignoresSafeArea())
            .navigationTitle("Username")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onAppear { text = services.people.username ?? "" }
    }

    private func save() {
        saving = true
        error = nil
        Task {
            do { try await services.people.setUsername(text); dismiss() } catch { self.error = error.localizedDescription }
            saving = false
        }
    }
}
