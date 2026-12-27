import Foundation
import Observation
import SwiftData
import UIKit
import BackgroundTasks
import PulseCore
import PulseKit

/// Composition root. Owns every service and wires them together. Views get
/// it from the environment; nothing else holds global state.
@MainActor
@Observable
final class AppServices {
    static let shared = AppServices()

    let provider: HealthKitProvider
    let healthContainer: ModelContainer
    let store: LocalStore
    let ingestionStatus: IngestionStatus
    let ingestion: IngestionEngine
    let settings: SettingsStore
    let entitlements: EntitlementManager
    let writer: HealthWriter
    let scoreService: ScoreService
    let insights: InsightsService
    let phraser = InsightPhraser()
    let ai = AIAvailability()
    let friends: FriendsService
    /// Finding and adding friends.
    let people: FriendDirectory
    let challengeData: ChallengeDataSource
    let calendar: Calendar
    /// Today's scores (observed by the dashboard).
    var todayScores: [ScoreKind: ScoreResult] = [:]
    /// When today's scores were last worked out, and the gym log they used.
    @ObservationIgnored private var scored: (at: Date, gym: Int)?
    /// Days-of-consistency streak (Today, Account, friends).
    private(set) var consistency: StreakInfo?

    private var observersStarted = false
    @ObservationIgnored private var pendingDays: Set<DayKey> = []
    @ObservationIgnored private var pendingMetrics: Set<MetricID> = []
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    private init() {
        PulseKitConfig.bootstrap()
        calendar = .pulse()
        provider = HealthKitProvider()
        provider.enteredBirthday = Profile.shared.birthday
        do {
            healthContainer = try HealthCache.makeContainer()
        } catch {
            // A corrupt cache is recoverable: everything can be re-read from HealthKit.
            healthContainer = try! HealthCache.makeContainer(inMemory: true)
        }
        store = HealthCache.makeStore(healthContainer)
        ingestionStatus = IngestionStatus()
        ingestion = IngestionEngine(provider: provider, store: store, status: ingestionStatus, calendar: calendar)
        let settingsStore = SettingsStore(cloudKitContainer: PulseKitConfig.iCloudContainer)
        settings = settingsStore
        entitlements = EntitlementManager()
        writer = HealthWriter(store: provider.store)
        scoreService = ScoreService(provider: provider, store: store, calendar: calendar)
        insights = InsightsService(store: store, scores: scoreService, calendar: calendar)
        challengeData = ChallengeDataSource(provider: provider, store: store, calendar: calendar)
        // Friend competitions via CloudKit sharing (see FriendsService).
        friends = FriendsService(containerID: PulseKitConfig.iCloudContainer)
        people = FriendDirectory(containerID: PulseKitConfig.iCloudContainer, friends: friends)

        let settings = self.settings
        let ingestion = self.ingestion
        Task {
            await ingestion.configure(preferredSources: settings.preferredSources, priority: settings.sourcePriority)
            await ingestion.setDataChangedHandler { days, metrics in
                await AppServices.shared.dataDidChange(days: days, metrics: metrics)
            }
        }
    }

    // MARK: Lifecycle

    var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: "onboardingComplete") }
        set { UserDefaults.standard.set(newValue, forKey: "onboardingComplete") }
    }

    /// Called from didFinishLaunching (also for background launches).
    nonisolated func startObserversIfAuthorized() {
        Task { @MainActor in
            guard self.hasCompletedOnboarding, !self.observersStarted else { return }
            self.observersStarted = true
            await self.ingestion.startObservers()
        }
    }

    func requestHealthAccess() async throws {
        ingestionStatus.phase = .authorizing
        let all = MetricRegistry.all.map(\.id)
        let writable = MetricRegistry.writable.map(\.id)
        try await provider.requestAuthorization(read: all, write: writable)
        hasCompletedOnboarding = true
        startObserversIfAuthorized()
        await ingestion.startBackfill()
        Self.scheduleBackgroundWork()
    }

    func didBecomeActive() {
        // Apple Intelligence can be turned on (or finish downloading) at any time.
        ai.refresh()
        guard hasCompletedOnboarding else { return }
        // Requests and invitations show as a badge on Challenges.
        if FriendDirectory.wasOn { Task { await refreshFriends() } }
        Task {
            await ingestion.configure(preferredSources: settings.preferredSources, priority: settings.sourcePriority)
            await ingestion.startBackfill()   // resumes if incomplete; no-op otherwise
            await ingestion.refreshAll()
            await afterDataChange()
        }
    }

    func didEnterBackground() {
        Self.scheduleBackgroundWork()
    }

    /// A sync reports each metric separately (60+ in a row when the app opens).
    /// Gather them and recompute scores once instead of once per metric. In the
    /// background there may be no "later", so do the work right away.
    func dataDidChange(days: Set<DayKey>, metrics: Set<MetricID>) async {
        if UIApplication.shared.applicationState == .background {
            await afterDataChange(days: days, metrics: metrics)
            return
        }
        pendingDays.formUnion(days)
        pendingMetrics.formUnion(metrics)
        guard flushTask == nil else { return }
        flushTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { flushTask = nil; return }
            let (d, m) = (pendingDays, pendingMetrics)
            pendingDays = []
            pendingMetrics = []
            flushTask = nil
            await afterDataChange(days: d, metrics: m)
        }
    }

    /// Hook for everything that depends on cached data: derived scores
    /// (Milestone 6), widget snapshot (Milestone 4), watch sync (Milestone 11).
    func afterDataChange(days: Set<DayKey> = [], metrics: Set<MetricID> = []) async {
        let scoreInputs: Set<MetricID> = [.hrv, .restingHeartRate, .sleep, .heartRate, .steps, .workout, .carbohydrates, .protein]
        let today = DayKey.today(calendar)
        if !days.isEmpty && (metrics.isEmpty || !metrics.isDisjoint(with: scoreInputs)) {
            // Sleep/HRV changes affect the following day's scores too.
            await scoreService.invalidate(days.union(days.map { $0.addingDays(1) }))
        }
        await refreshScores(force: days.contains(today) || metrics.isEmpty)
        if !days.isEmpty { await insights.invalidate() }
        let widgetScores = [ScoreKind.readiness, .sleep, .strain, .energy].compactMap { k -> WidgetSnapshot.Score? in
            guard let r = todayScores[k] else { return nil }
            return WidgetSnapshot.Score(kind: k.rawValue, value: r.value, label: r.label, isEstimated: r.isEstimated)
        }
        await challengeData.invalidate(days)
        await refreshConsistency()
        await syncFriendScores()
        await WidgetSnapshotWriter.write(services: self, scores: widgetScores, challenge: topChallengeStanding())
    }

    /// Competitions, then friends, which depend on the account check.
    func refreshFriends() async {
        await friends.refresh()
        await people.refresh()
    }

    /// Uploads this device's daily values for active friend competitions
    /// (computed on-device; manual and estimated data excluded).
    func syncFriendScores(force: Bool = false) async {
        let data = challengeData
        await friends.syncMyScores(today: DayKey.today(calendar), force: force) { challenge, days in
            await data.dailyValues(challenge, today: DayKey.today(), days: days)
        }
    }

    /// Daily step and exercise targets, from the user's goals.
    var stepGoal: Double { dailyGoal(.steps) ?? 8000 }
    var exerciseGoal: Double { dailyGoal(.exerciseTime) ?? 30 }

    func dailyGoal(_ id: MetricID) -> Double? {
        settings.goals.first { $0.metric == id && $0.period == .day && $0.direction == .atLeast }?.target
    }

    /// Recomputes the streak and, if the user shares it, tells their friends.
    func refreshConsistency() async {
        let today = DayKey.today(calendar)
        var values: [MetricID: [DayKey: Double]] = [:]
        for id in [MetricID.steps, .exerciseTime, .workout] {
            guard let m = MetricRegistry.type(id) else { continue }
            let rows = (try? await store.aggregates(id, period: .day, from: today.addingDays(-400), to: today)) ?? []
            values[id] = Dictionary(rows.filter { !$0.isEstimated }.compactMap { r in r.value(for: m.dailyStatistic).map { (r.day, $0) } },
                                    uniquingKeysWith: { a, _ in a })
        }
        let gymDays = GymStore.shared.workouts.filter { !$0.isSample }.map { DayKey($0.date, calendar: calendar) }
        let info = Consistency.compute(steps: values[.steps] ?? [:], exerciseMinutes: values[.exerciseTime] ?? [:],
                                       workoutDays: Set((values[.workout] ?? [:]).keys).union(gymDays),
                                       stepGoal: stepGoal, exerciseGoal: exerciseGoal, today: today)
        if info != consistency { consistency = info }
        await updateSummaries(today: today, values: values, gymDays: Set(gymDays), streak: info.current)
        await friends.syncMyStreak(info.current)
    }

    /// Gives the evening notification its numbers: today, and Sunday to today.
    private func updateSummaries(today: DayKey, values: [MetricID: [DayKey: Double]], gymDays: Set<DayKey>, streak: Int) async {
        let start = NotificationPlan.weekStart(today)
        let steps = values[.steps] ?? [:], exercise = values[.exerciseTime] ?? [:]
        let workouts = Set((values[.workout] ?? [:]).keys).union(gymDays)
        let sleepRows = (try? await store.aggregates(.sleep, period: .day, from: start, to: today)) ?? []
        let sleep = Dictionary(sleepRows.filter { !$0.isEstimated }.compactMap { r in r.value(for: .durationMinutes).map { (r.day, $0) } },
                               uniquingKeysWith: { a, _ in a })
        func numbers(_ days: [DayKey]) -> SummaryNumbers {
            func total(_ v: [DayKey: Double]) -> Double? { let x = days.compactMap { v[$0] }; return x.isEmpty ? nil : x.reduce(0, +) }
            let nights = days.compactMap { sleep[$0] }.filter { $0 > 0 }
            return SummaryNumbers(steps: total(steps), exerciseMinutes: total(exercise),
                                  sleepMinutes: nights.isEmpty ? nil : nights.reduce(0, +) / Double(nights.count),
                                  workoutDays: days.filter(workouts.contains).count,
                                  goalDays: days.filter { (steps[$0] ?? 0) >= stepGoal || (exercise[$0] ?? 0) >= exerciseGoal || workouts.contains($0) }.count,
                                  streak: streak)
        }
        await Notifier.shared.update(name: friends.displayName, day: numbers([today]), week: numbers(DayKey.range(start, through: today)))
    }

    /// Best-ranked active friend competition (for widgets and the watch).
    func topChallengeStanding() -> WidgetSnapshot.ChallengeStanding? {
        let today = DayKey.today(calendar)
        var best: WidgetSnapshot.ChallengeStanding?
        for comp in friends.competitions where comp.isActive(on: today) {
            let st = friends.standings(comp, today: today)
            guard st.count > 1, let me = st.first(where: \.isMe) else { continue }
            if best == nil || me.rank < best!.rank {
                best = .init(title: comp.challenge.title, rank: me.rank, participants: st.count, score: me.score)
            }
        }
        return best
    }

    /// Readiness and energy move with time and with workouts logged here, so they
    /// are worked out again every few minutes while the user is looking.
    func refreshStaleScores() async {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "demoTab") != nil { return }
        #endif
        if let s = scored, Date().timeIntervalSince(s.at) < 5 * 60, s.gym == GymStore.shared.revision, !todayScores.isEmpty { return }
        await refreshScores(force: true)
    }

    func refreshScores(force: Bool = false) async {
        let today = DayKey.today(calendar)
        let recent = GymStore.shared.workouts.filter { DayKey($0.date, calendar: calendar) >= today.addingDays(-1) }
        await scoreService.configure(preferredSources: settings.preferredSources, priority: settings.sourcePriority,
                                     sleepGoalMinutes: settings.preferences.sleepGoalMinutes, sessions: recent.compactMap(\.effortSession))
        if force { scored = (Date(), GymStore.shared.revision) }
        todayScores = await scoreService.scores(for: DayKey.today(calendar), force: force)
    }

    /// Changing a metric's preferred source recomputes its history.
    func setPreferredSource(_ key: String?, for metric: MetricID) {
        settings.setPreferredSource(key, for: metric)
        Task {
            await ingestion.configure(preferredSources: settings.preferredSources, priority: settings.sourcePriority)
            await ingestion.rebuild(metric)
        }
    }

    /// After a manual write: pull it back through the normal ingestion path
    /// (so it is normalized, tagged isManual and aggregated like any sample).
    func didWrite(_ metrics: [MetricID]) async {
        for id in metrics {
            if let m = MetricRegistry.type(id) { await ingestion.syncIncremental(m) }
        }
    }

    /// Deletes a food this app logged from Apple Health.
    func deleteFood(_ f: LoggedFood) async throws {
        try await writer.deleteFood(f.parts)
        await didWrite(FoodDay.metrics)
    }

    /// Daily target for calories, protein, carbs, fat or water, whichever
    /// direction the user picked.
    func nutritionGoal(_ id: MetricID) -> Goal? {
        settings.goals.first { $0.metric == id && $0.period == .day }
    }

    /// Saves a new weight to Apple Health.
    func logWeight(kg: Double) async throws {
        guard (20...400).contains(kg) else {
            throw NSError(domain: "Weight", code: 1, userInfo: [NSLocalizedDescriptionKey: "That weight doesn't look right. Check the number and unit."])
        }
        try await writer.log(.bodyMass, value: kg, at: Date())
        await didWrite([.bodyMass])
    }

    /// Age sets heart rate zones, so recent scores are worked out again.
    /// Pass nil to go back to the birthday in Apple Health.
    func setBirthday(_ b: DayKey?) async {
        Profile.shared.birthday = b
        provider.enteredBirthday = b
        let today = DayKey.today(calendar)
        await scoreService.invalidate(Set(DayKey.range(today.addingDays(-30), through: today)))
        await refreshScores(force: true)
    }

    /// Custom metrics are local-only: write straight to the cache.
    func logCustom(_ def: CustomMetricDefinition, value: Double, at date: Date) async {
        try? await store.upsert([def.sample(value: value, date: date)])
        let day = DayKey(date, calendar: calendar)
        let samples = (try? await store.samples(def.metricID, from: day.date(calendar), to: day.addingDays(1).date(calendar))) ?? []
        let rows = Aggregator.daily(def.metricType, samples: samples, options: .init(calendar: calendar))
        try? await store.upsert(rows)
        ingestionStatus.dataChanged()
    }

    nonisolated static func scheduleBackgroundWork() {
        let backfill = BGProcessingTaskRequest(identifier: PulseKitConfig.backfillTaskIdentifier)
        backfill.requiresNetworkConnectivity = false
        backfill.requiresExternalPower = false
        try? BGTaskScheduler.shared.submit(backfill)

        let refresh = BGAppRefreshTaskRequest(identifier: PulseKitConfig.refreshTaskIdentifier)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(refresh)
    }

    /// "Delete my data": leaves and ends competitions, clears iCloud settings
    /// and everything stored on this device. Apple Health is not touched.
    /// Returns a message if something shared with friends couldn't be removed.
    /// The caller resets `Profile`, which brings the setup screens back.
    func eraseEverything() async -> String? {
        flushTask?.cancel()
        pendingDays = []
        pendingMetrics = []
        var problem: String?
        do { try await friends.leaveAll() } catch { problem = error.localizedDescription }
        do { try await people.deleteAll() } catch { problem = problem ?? error.localizedDescription }
        await ingestion.cancelBackfill()
        await ingestion.stopObservers()
        observersStarted = false
        try? await store.eraseEverything()
        settings.eraseAll()
        GymStore.shared.eraseAll()
        SplitStore.shared.eraseAll()
        await insights.invalidate()
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true))
        WidgetSnapshotWriter.clear(day: DayKey.today(calendar))
        Notifier.shared.reset()
        friends.displayName = ""
        friends.sharesStreak = false
        todayScores = [:]
        consistency = nil
        ingestionStatus.phase = .idle
        ingestionStatus.progress = 0
        provider.enteredBirthday = nil
        hasCompletedOnboarding = false
        return problem
    }

    /// Wipes the local cache (HealthKit data is untouched) and re-imports.
    func resetCache() async {
        await ingestion.cancelBackfill()
        try? await store.resetAll()
        ingestionStatus.progress = 0
        await ingestion.startBackfill()
    }
}
