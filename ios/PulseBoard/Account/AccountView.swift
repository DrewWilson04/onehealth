import SwiftUI
import PulseCore
import PulseKit

/// Account: name and streak, where the app opens, body map, goals, data and legal.
struct AccountView: View {
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @Environment(IngestionStatus.self) private var status
    @Environment(AIAvailability.self) private var ai
    @State private var profile = Profile.shared
    @State private var naming = false
    @State private var weight: Double?
    @State private var editingWeight = false
    @State private var editingBirthday = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ScreenTitle("Account")
                header
                startScreen
                AccentPicker()
                yourBody
                AccountGroup("Today and goals") {
                    AccountRow("Notifications", "bell.fill", Midnight.energy, value: Notifier.shared.level.title) { NotificationSettingsView() }
                    AccountRow("At a glance tiles", "square.grid.2x2.fill", Midnight.steps, value: "\(profile.tiles.count) shown") { TilesSettingsView() }
                    AccountRow("Goals", "target", Midnight.accent) { GoalsView() }
                    AccountRow("Calorie, macro and water goals", "fork.knife", Midnight.improving) { NutritionGoalsView() }
                    AccountRow("Units", "ruler", Midnight.strain, value: UnitPrefs(settings.preferences).imperial ? "lb, mi" : "kg, km") { UnitsSettingsView() }
                }
                AccountGroup("Your health data") {
                    AccountRow("Trends", "chart.xyaxis.line", Midnight.accent) { TrendsHomeView() }
                    AccountRow("Activity", "figure.run", Midnight.calories) { SectionView(section: .activity) }
                    AccountRow("Sleep", "bed.double.fill", Midnight.sleep) { SectionView(section: .sleep) }
                    AccountRow("Heart", "heart.fill", Midnight.heart) { SectionView(section: .heart) }
                    AccountRow("Body and nutrition", "fork.knife", Midnight.improving) { SectionView(section: .body) }
                    if ai.isAvailable { AccountRow("Insights", "sparkles", Midnight.energy) { InsightsView() } }
                }
                AccountGroup("Data and devices") {
                    AccountRow("Apple Health access", "heart.text.square.fill", Midnight.heart) { PermissionsView() }
                    AccountRow("Sources and priority", "square.stack.3d.up.fill", Midnight.strain) { SourcesView() }
                    AccountRow("iCloud sync", "icloud.fill", Midnight.sleep) { SyncSettingsView() }
                    AccountRow("Export data", "square.and.arrow.up", Midnight.secondary, value: "CSV, PDF") { ExportView() }
                    AccountRow("Privacy controls", "hand.raised.fill", Midnight.improving) { PrivacyControlsView() }
                }
                AccountGroup("About") {
                    AccountRow("How scores work", "function", Midnight.energy) { AboutScoresView() }
                    AccountRow("Terms of Service", "doc.text", Midnight.secondary) { LegalView(document: .terms) }
                    AccountRow("Privacy Policy", "lock.fill", Midnight.improving) { LegalView(document: .privacy) }
                    if Feature.proGatingEnabled { AccountRow("Subscription", "star.fill", Midnight.accent) { SubscriptionSettingsView() } }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(PulseKitConfig.appName) is not a medical device and does not give medical advice. Its scores are our own estimates and are not equivalent to WHOOP, Garmin or Oura scores.")
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                }
                .font(.caption).foregroundStyle(Midnight.tertiary)
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .midnightScreen()
        .nameEditor(isPresented: $naming)
        .sheet(isPresented: $editingWeight) { WeightEditor(currentKg: weight) { weight = $0 }.presentationDetents([.medium]) }
        .sheet(isPresented: $editingBirthday) { BirthdayEditor().presentationDetents([.medium, .large]) }
        .loadWhenActive("\(status.dataRevision)") {
            if let m = MetricRegistry.type(.bodyMass) {
                weight = (try? await services.store.latestAggregate(.bodyMass))?.value(for: m.dailyStatistic)
            }
        }
    }

    private var header: some View {
        let name = services.friends.displayName
        return MidnightCard(padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Text(name.prefix(1).uppercased()).font(Midnight.display(26)).foregroundStyle(Midnight.background)
                        .frame(width: 60, height: 60).background(Midnight.accent, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name.isEmpty ? "Add your name" : name).font(Midnight.display(22)).foregroundStyle(Midnight.text)
                        if let s = services.consistency, s.current > 0 {
                            StreakLabel(days: s.current)
                        } else {
                            Text("No streak yet").font(.caption).foregroundStyle(Midnight.secondary)
                        }
                    }
                    Spacer()
                    Button { naming = true } label: { Image(systemName: "pencil").frame(width: 44, height: 44) }
                        .accessibilityLabel("Edit name")
                }
                Divider().overlay(Midnight.divider)
                ShareStreakToggle()
            }
        }
    }

    private var startScreen: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Open the app on")
            Picker("Open the app on", selection: $profile.startTab) {
                ForEach([AppTab.today, .gym, .challenges]) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var yourBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Your body")
            MidnightCard {
                VStack(alignment: .leading, spacing: 14) {
                    BodyPicker()
                    Divider().overlay(Midnight.divider)
                    fact("Weight", weight.map { Fmt.value($0, metric: MetricRegistry.type(.bodyMass)!) } ?? "Add") { editingWeight = true }
                    Divider().overlay(Midnight.divider)
                    fact("Age", BirthdayEditor.age(services, profile).map { "\($0)" } ?? "Add birthday") { editingBirthday = true }
                }
            }
        }
    }

    private func fact(_ a: String, _ b: String, edit: @escaping () -> Void) -> some View {
        Button(action: edit) {
            HStack {
                Text(a).foregroundStyle(Midnight.text)
                Spacer()
                Text(b).foregroundStyle(Midnight.secondary)
                Image(systemName: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(Midnight.accent).accessibilityHidden(true)
            }
            .font(.subheadline)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edits it")
    }
}

/// Male or female figure for the muscle map; starts from Apple Health.
struct BodyPicker: View {
    @Environment(AppServices.self) private var services
    @State private var profile = Profile.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Muscle map").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
            Picker("Muscle map", selection: Binding(get: { current }, set: { profile.body = $0 })) {
                ForEach(Profile.Body.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text("Only changes the figures in your gym log.").font(.caption).foregroundStyle(Midnight.secondary)
        }
    }

    private var current: Profile.Body { Self.isFemale(services) ? .female : .male }

    /// The user's choice, or what Apple Health says until they choose.
    static func isFemale(_ services: AppServices) -> Bool {
        Profile.shared.body.map { $0 == .female } ?? (services.provider.biologicalSex() == .female)
    }
}

struct ShareStreakToggle: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        Toggle(isOn: Binding(get: { services.friends.sharesStreak }, set: { on in
            services.friends.sharesStreak = on
            Task { await services.refreshConsistency() }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Show my streak to friends").font(.subheadline.weight(.semibold)).foregroundStyle(Midnight.text)
                Text("Only people in your competitions see it.").font(.caption).foregroundStyle(Midnight.secondary)
            }
        }
        .tint(Midnight.improving)
    }
}

// MARK: Rows

struct AccountGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title)
            MidnightCard(padding: 0) { VStack(spacing: 0) { content } }
        }
    }
}

struct AccountRow<Destination: View>: View {
    let title: String
    let symbol: String
    let color: Color
    var value: String?
    @ViewBuilder var destination: () -> Destination

    init(_ title: String, _ symbol: String, _ color: Color, value: String? = nil, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.value = value
        self.destination = destination
    }

    var body: some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline).foregroundStyle(color)
                    .frame(width: 32, height: 32)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(title).foregroundStyle(Midnight.text)
                Spacer()
                if let value { Text(value).font(.subheadline).foregroundStyle(Midnight.secondary) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Midnight.tertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct UnitsSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    var body: some View {
        Form {
            Picker("Units", selection: Binding(get: { settings.preferences.unitSystem }, set: { v in settings.update { $0.unitSystem = v } })) {
                Text("Automatic").tag(UserPreferences.UnitSystem.automatic)
                Text("Metric").tag(UserPreferences.UnitSystem.metric)
                Text("Imperial").tag(UserPreferences.UnitSystem.imperial)
            }
            .pickerStyle(.inline)
        }
        .navigationTitle("Units")
    }
}

/// What is shared, plus rebuild and delete.
struct PrivacyControlsView: View {
    @Environment(AppServices.self) private var services
    @Environment(IngestionStatus.self) private var status
    @State private var profile = Profile.shared
    @State private var confirmRebuild = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                Label("Your health data stays on your devices. We have no servers and can't see it.", systemImage: "lock.fill")
                Label("People in your competitions see your name and one daily total for that competition.", systemImage: "person.2.fill")
                Label("If you turn on friends, your name, username and who you've added are in the app's shared iCloud area, so people can find you.", systemImage: "person.badge.plus")
                Label("When you look up a food, its name or barcode goes to USDA or Open Food Facts. Nothing about you is added.", systemImage: "fork.knife")
                ShareStreakToggle()
            } header: { Text("What's shared") }

            if !profile.hiddenPeople.isEmpty {
                Section { Button("Show hidden names again") { profile.hiddenPeople = [] } }
            }

            Section {
                LabeledContent("History import", value: importStatus)
                Button("Rebuild from Apple Health") { confirmRebuild = true }
            } header: { Text("Data on this device") } footer: {
                Text("If numbers look wrong, this reads everything from Apple Health again.")
            }

            Section {
                Button(deleting ? "Deleting…" : "Delete my data", role: .destructive) { confirmDelete = true }.disabled(deleting)
            } footer: {
                Text("Leaves your competitions, removes your friends, username and what you shared, and deletes everything \(PulseKitConfig.appName) stored on this device and in your iCloud. Entries saved to Apple Health stay there; you can delete those in the Health app.")
            }
        }
        .navigationTitle("Privacy controls")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Rebuild from Apple Health?", isPresented: $confirmRebuild, titleVisibility: .visible) {
            Button("Rebuild") { Task { await services.resetCache() } }
        } message: { Text("Your Apple Health data isn't changed. This can take a few minutes.") }
        .confirmationDialog("Delete all your \(PulseKitConfig.appName) data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { delete() }
        } message: { Text("This can't be undone. Competitions you started end for everyone.") }
        .alert("Your data on this device is deleted", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { Profile.shared.reset() }
        } message: {
            Text("Some shared scores couldn't be removed from iCloud: \(problem ?? ""). Connect to the internet and use Delete my data again.")
        }
    }

    private func delete() {
        deleting = true
        Task {
            problem = await services.eraseEverything()
            // With nothing left to report, go straight back to setup.
            if problem == nil { Profile.shared.reset() }
            deleting = false
        }
    }

    private var importStatus: String {
        switch status.phase {
        case .complete: return "Complete"
        case .recent, .history: return "\(Int(status.progress * 100))%"
        case .paused: return "Paused"
        case .authorizing: return "Waiting for permission"
        case .idle: return status.progress >= 1 ? "Complete" : "Not started"
        }
    }
}
