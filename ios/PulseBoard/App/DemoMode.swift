#if DEBUG
import SwiftUI
import PulseCore
import PulseKit

/// Fills an empty simulator with example data for screenshots. Debug builds
/// only, and only when launched with `-demoTab today|gym|challenges|account`.
/// `-demoScreen` also opens one of the screens in `DemoScreen`.
/// Never writes to Apple Health.
@MainActor
enum DemoMode {
    static func prepareIfRequested() async {
        guard let raw = UserDefaults.standard.string(forKey: "demoTab"), let tab = AppTab(rawValue: raw) else { return }
        let services = AppServices.shared
        let cal = services.calendar
        let today = DayKey.today(cal)

        var rows: [DailyAggregate] = []
        for ago in 0...45 {
            let wave = sin(Double(ago) * 1.3), recent = ago <= 7
            func add(_ id: MetricID, _ v: Double) {
                rows.append(DailyAggregate(metric: id, day: today.addingDays(-ago), sum: v, average: v, latest: v, count: 1))
            }
            add(.steps, ago == 0 ? 6842 : (recent ? 8400 : 8950) + wave * 1200)
            add(.exerciseTime, ago == 0 ? 32 : (recent ? 41 : 36) + wave * 8)
            add(.activeEnergy, ago == 0 ? 412 : 560 + wave * 80)
            add(.restingHeartRate, (recent ? 52 : 55) + wave)
            add(.hrv, (recent ? 68 : 62) + wave * 4)
            add(.sleep, (recent ? 451 : 433) + wave * 20)
            add(.heartRate, 64 + wave * 3)
            add(.bodyMass, 82.5 + Double(ago) * 0.02)
        }
        try? await services.store.upsert(rows)
        await addFood(services, today: today)

        var sleep: [Sample] = []
        for ago in 0...10 {
            var t = today.addingDays(-ago).date(cal).addingTimeInterval(-62 * 60)
            for (i, part) in [(SleepStage.core, 80.0), (.deep, 50), (.rem, 40), (.awake, 18), (.core, 110), (.deep, 34), (.rem, 68), (.core, 62)].enumerated() {
                let end = t.addingTimeInterval(part.1 * 60)
                sleep.append(Sample(id: "demo-\(ago)-\(i)", type: .sleep, value: Double(part.0.rawValue), unit: .stageCode, start: t, end: end,
                                    source: SourceRef(bundleId: "com.apple.health.demo", name: "Apple Watch")))
                t = end
            }
        }
        try? await services.store.upsert(sleep)

        if !GymStore.shared.hasSamples {
            GymStore.shared.loadSampleWeek()
            // What a watch records: no exercises, so Today offers to add them.
            var watch = GymWorkout(date: Date().addingTimeInterval(-75 * 3600), name: "Strength Training", durationMinutes: 46,
                                   exercises: [GymExercise(name: "Strength Training", minutes: 46, muscles: [])], healthKitID: "demo-watch",
                                   activityType: "traditionalStrengthTraining")
            watch.energyKcal = 312
            watch.averageHeartRate = 118
            watch.sourceName = "Garmin Connect"
            watch.recordedElsewhere = true
            GymStore.shared.add(watch)
            // Biceps again while they were red, so they turn purple.
            GymStore.shared.add(GymWorkout(date: Date().addingTimeInterval(-14 * 3600), name: "Arms", durationMinutes: 20,
                                           exercises: [GymExercise(name: "Barbell curl", sets: 3, reps: 10, muscles: [.biceps])], isSample: true))
        }
        services.friends.displayName = "Alex"
        services.friends.loadExample()
        services.people.loadExample()
        await services.refreshScores(force: true)
        services.todayScores[.strain] = ScoreResult(kind: .strain, day: today, value: 11.4)
        services.todayScores[.energy] = ScoreResult(kind: .energy, day: today, value: 64)
        await services.refreshConsistency()
        Profile.shared.startTab = tab
        Profile.shared.acceptedTermsVersion = Profile.currentTermsVersion
        Profile.shared.setupComplete = true
        services.ingestionStatus.dataChanged(minInterval: 0)
    }
}

private extension DemoMode {
    static func addFood(_ services: AppServices, today: DayKey) async {
        let cal = services.calendar
        let eaten: [(String, MealSlot, Int, [Double])] = [
            ("Oatmeal with banana", .breakfast, 8, [380, 12, 68, 7]), ("Protein shake, chocolate", .snack, 10, [150, 30, 4, 2.5]),
            ("Chicken burrito bowl", .lunch, 13, [720, 48, 72, 26]),
        ]
        let ids: [MetricID] = [.dietaryEnergy, .protein, .carbohydrates, .fat]
        let me = SourceRef(bundleId: Bundle.main.bundleIdentifier ?? "", name: PulseKitConfig.appName)
        var samples: [Sample] = [], rows: [DailyAggregate] = []
        for (name, meal, hour, values) in eaten {
            let t = today.date(cal, hour: hour)
            for (id, v) in zip(ids, values) {
                samples.append(Sample(id: "demo-\(id.rawValue)-\(hour)", type: id, value: v, unit: id == .dietaryEnergy ? .kcal : .gram, start: t, end: t,
                                      source: me, isManual: true, metadata: [FoodDay.nameKey: name, FoodDay.mealKey: meal.rawValue]))
            }
        }
        for (hour, ml) in [(9, 473.0), (14, 473.0)] {
            let t = today.date(cal, hour: hour)
            samples.append(Sample(id: "demo-water-\(hour)", type: .water, value: ml, unit: .milliliter, start: t, end: t, source: me, isManual: true))
        }
        for id in ids + [.water] {
            rows.append(DailyAggregate(metric: id, day: today, sum: samples.filter { $0.type == id }.reduce(0) { $0 + $1.value }, count: 1))
        }
        for (ago, kcal) in [2310.0, 2050, 2480, 0, 2190, 2260].enumerated() where kcal > 0 {
            rows.append(DailyAggregate(metric: .dietaryEnergy, day: today.addingDays(-ago - 1), sum: kcal, count: 1))
        }
        try? await services.store.upsert(samples)
        try? await services.store.upsert(rows)
        let goals: [(MetricID, Double)] = [(.dietaryEnergy, 2400), (.protein, 160), (.carbohydrates, 260), (.fat, 75)]
        for (id, target) in goals { services.settings.saveGoal(Goal(id: "nutrition.\(id.rawValue)", metric: id, target: target)) }
    }
}

/// Opens a single screen for a screenshot.
struct DemoScreen: ViewModifier {
    @State private var name: String?

    func body(content: Content) -> some View {
        content
            .task {
                try? await Task.sleep(for: .seconds(5))
                let wanted = UserDefaults.standard.string(forKey: "demoScreen")
                if wanted == "collapsed" { UserDefaults.standard.set(false, forKey: "section.app") }
                name = wanted
            }
            .fullScreenCover(isPresented: Binding(get: { name != nil }, set: { if !$0 { name = nil } })) { screen }
    }

    @ViewBuilder private var screen: some View {
        let workouts = GymStore.shared.workouts
        switch name {
        case "overview": NavigationStack { if let w = workouts.first(where: { $0.name == "Push day" }) { WorkoutOverviewView(workoutID: w.id) } }
        case "female":
            NavigationStack { if let w = workouts.first(where: { $0.name == "Pull day" }) { WorkoutOverviewView(workoutID: w.id) } }
                .onAppear { Profile.shared.body = .female }
        case "rows": NavigationStack { DemoRows() }
        case "collapsed":
            NavigationStack { ChallengesView() }
        case "addfriend": AddFriendView()
        case "notifications": NavigationStack { NotificationSettingsView() }
        case "friends": NavigationStack { FriendsListView() }
        case "red", "blue":
            NavigationStack { AccountView() }.onAppear { AccentStore.shared.choice = AccentChoice(rawValue: name ?? "") ?? .yellow }
        case "nutrition": NavigationStack { TodayView(page: .nutrition) }
        case "foodgoals": NavigationStack { NutritionGoalsView(isSheet: true) }
        case "split": NavigationStack { SplitDetailView(id: WorkoutSplit.readyMade[0].id) }
        case "splitedit": SplitEditView(split: WorkoutSplit.readyMade[0].copy())
        case "splits": NavigationStack { ScrollView { SplitsSection().padding(20) }.background(Midnight.background.ignoresSafeArea()) }
        case "readiness": NavigationStack { ScoreDetailView(kind: .readiness) }
        case "plan":
            NavigationStack { GymView() }.onAppear { GymStore.shared.startLive(following: WorkoutSplit.readyMade[0].days[0]) }
        case "biceps": MuscleGroupSheet(group: .arms) {}
        case "history": NavigationStack { GymHistoryView() }
        case "results": FoodSearchView(start: .search("Fairlife shake 30g")) {}
        case "details": AddDetailsView()
        case "edit": if let w = workouts.first { WorkoutEditView(workout: w) }
        case "colors": RecoveryInfoView()
        case "log": LogAnythingView(request: LogRequest())
        case "food": FoodSearchView(start: .search("")) {}
        case "portion":
            NavigationStack {
                FoodPortionView(food: FoodItem(id: "demo", name: "Protein shake, chocolate", brand: "Example", source: .usda, unit: .milliliter,
                                               base: Nutrients(kcal: 44, protein: 8.8, carbs: 1.2, fat: 0.7, sugar: 0.6, sodium: 68), servingAmount: 340,
                                               servingText: "1 bottle"), query: FoodQuery("shake")) {}
            }
        case "birthday": BirthdayEditor()
        case "weight": WeightEditor(currentKg: 82.5) { _ in }
        default: EmptyView()
        }
    }
}

/// Recent workouts with one swiped open.
private struct DemoRows: View {
    @State private var openRow = GymStore.shared.workouts.dropFirst().first?.id

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(GymStore.shared.workouts.prefix(5)) { w in
                    SwipeWorkoutRow(workout: w, openRow: $openRow) {} onEdit: {} onDelete: {}
                }
            }
            .padding(20)
        }
        .background(Midnight.background.ignoresSafeArea())
    }
}
#endif
