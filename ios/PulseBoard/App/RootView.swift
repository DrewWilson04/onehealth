import SwiftUI
import PulseCore
import PulseKit

enum AppTab: String, CaseIterable, Identifiable {
    case today, gym, challenges, account
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .gym: return "Gym"
        case .challenges: return "Challenges"
        case .account: return "Account"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max.fill"
        case .gym: return "dumbbell.fill"
        case .challenges: return "trophy.fill"
        case .account: return "person.crop.circle.fill"
        }
    }
}

struct RootView: View {
    @Environment(AppServices.self) private var services
    @State private var profile = Profile.shared

    var body: some View {
        Group {
            if profile.needsSetup { SetupView() } else { MainTabs() }
        }
        .preferredColorScheme(.dark)
        .tint(Midnight.accent)
    }
}

/// Four tabs and a + button. Visited tabs stay alive so switching is instant,
/// but only the one on screen loads data (see `loadWhenActive`).
private struct MainTabs: View {
    @Environment(AppServices.self) private var services
    @State private var tab = Profile.shared.startTab
    @State private var visited: Set<AppTab> = [Profile.shared.startTab]
    @State private var logging: LogRequest?
    @State private var addingFriend = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(AppTab.allCases.filter(visited.contains)) { t in
                    NavigationStack { screen(t) }
                        .environment(\.isActiveTab, t == tab)
                        .opacity(t == tab ? 1 : 0)
                        .allowsHitTesting(t == tab)
                        .accessibilityHidden(t != tab)
                }
            }
            tabBar
        }
        .background(Midnight.background.ignoresSafeArea())
        .sheet(item: $logging) { LogAnythingView(request: $0) }
        .sheet(isPresented: $addingFriend) { AddFriendView() }
        .onChange(of: services.people.openedLink, initial: true) { _, id in
            guard id != nil else { return }
            Task {
                // If Add friends is already open, it picks the link up itself.
                try? await Task.sleep(for: .milliseconds(400))
                if services.people.openedLink != nil { select(.challenges); addingFriend = true }
            }
        }
        .alert("You joined \(services.friends.justJoined ?? "")",
               isPresented: Binding(get: { services.friends.justJoined != nil }, set: { if !$0 { services.friends.justJoined = nil } })) {
            Button("See it") { select(.challenges) }
        } message: { Text("Your score appears on the leaderboard as your iPhone and Watch sync.") }
    }

    @ViewBuilder private func screen(_ t: AppTab) -> some View {
        switch t {
        case .today: TodayView()
        case .gym: GymView()
        case .challenges: ChallengesView()
        case .account: AccountView()
        }
    }

    private func select(_ t: AppTab) {
        visited.insert(t)
        tab = t
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            item(.today)
            item(.gym)
            Button { logging = LogRequest() } label: {
                Image(systemName: "plus").font(.title2.weight(.heavy)).foregroundStyle(Midnight.background)
                    .frame(width: 54, height: 54)
                    .background(Midnight.accent, in: Circle())
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Log something")
            item(.challenges)
            item(.account)
        }
        .padding(.top, 8)
        .padding(.horizontal, 6)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(Midnight.tabBar.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Midnight.cardBorder).frame(height: 1) }
    }

    /// Friend requests and competition invitations to answer.
    private func waiting(_ t: AppTab) -> Int { t == .challenges ? services.people.waiting : 0 }

    private func item(_ t: AppTab) -> some View {
        Button { select(t) } label: {
            VStack(spacing: 4) {
                Image(systemName: t.symbol).font(.system(size: 20))
                    .overlay(alignment: .topTrailing) {
                        if waiting(t) > 0 {
                            Text("\(waiting(t))").font(.caption2.weight(.heavy)).foregroundStyle(Midnight.text)
                                .frame(minWidth: 17, minHeight: 17).background(Midnight.heart, in: Capsule()).offset(x: 12, y: -6)
                        }
                    }
                Text(t.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(t == tab ? Midnight.accent : Midnight.tertiary)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(t == tab ? .isSelected : [])
        .accessibilityValue(waiting(t) > 0 ? "\(waiting(t)) waiting" : "")
    }
}
