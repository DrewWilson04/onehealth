import SwiftUI
import Observation
import PulseCore
import PulseKit

/// Tiles the user can put in "At a glance".
enum GlanceTile: String, CaseIterable, Identifiable {
    case steps, exercise, heartRate, energy, activeCalories, hrv, water, weight, foodCalories, distance
    var id: String { rawValue }
    static let defaults: [GlanceTile] = [.steps, .exercise, .heartRate, .energy, .activeCalories, .hrv]

    var title: String {
        switch self {
        case .steps: return "Steps"
        case .exercise: return "Exercise"
        case .heartRate: return "Heart rate"
        case .energy: return "Energy"
        case .activeCalories: return "Active calories"
        case .hrv: return "HRV"
        case .water: return "Water"
        case .weight: return "Weight"
        case .foodCalories: return "Calories eaten"
        case .distance: return "Distance"
        }
    }

    /// Nil for Energy, which is a score.
    var metric: MetricID? {
        switch self {
        case .steps: return .steps
        case .exercise: return .exerciseTime
        case .heartRate: return .heartRate
        case .energy: return nil
        case .activeCalories: return .activeEnergy
        case .hrv: return .hrv
        case .water: return .water
        case .weight: return .bodyMass
        case .foodCalories: return .dietaryEnergy
        case .distance: return .distanceWalkingRunning
        }
    }

    var symbol: String {
        switch self {
        case .energy: return "battery.75percent"
        case .steps: return "figure.walk"
        case .exercise: return "bolt.fill"
        default: return metric.flatMap(MetricRegistry.type)?.symbol ?? "square"
        }
    }

    var color: Color {
        switch self {
        case .steps, .distance: return Midnight.steps
        case .exercise: return Midnight.accent
        case .heartRate: return Midnight.heart
        case .energy: return Midnight.energy
        case .activeCalories, .foodCalories: return Midnight.calories
        case .hrv: return Midnight.sleep
        case .water: return Midnight.strain
        case .weight: return Midnight.improving
        }
    }
}

/// Everything on the Today tab that comes from the local database, loaded in one pass.
@MainActor
@Observable
final class TodayModel {
    struct Tile: Identifiable {
        var tile: GlanceTile
        var value: String
        var detail: String
        var progress: Double?
        var id: String { tile.rawValue }
    }
    struct Trend: Identifiable {
        var metric: MetricType
        var comparison: PeriodComparison
        var id: String { metric.id.rawValue }
    }

    private(set) var tiles: [Tile] = []
    private(set) var trends: [Trend] = []
    private(set) var advice: [DailyAdvice] = []
    private(set) var lastNight: SleepNight?
    private(set) var averageSleep: Double?
    private(set) var loaded = false
    private(set) var hasAnyData = false

    static let trendMetrics: [MetricID] = [.restingHeartRate, .hrv, .sleep, .steps, .exerciseTime, .activeEnergy, .bodyMass]

    func load(services: AppServices, tiles order: [GlanceTile]) async {
        let cal = services.calendar
        let today = DayKey.today(cal)
        await GymStore.shared.refresh(services: services)

        // Each metric's last 38 days are read once and shared by tiles and trends.
        var rows: [MetricID: [DailyAggregate]] = [:]
        for id in Set(order.compactMap(\.metric) + Self.trendMetrics + [.steps]) {
            rows[id] = (try? await services.store.aggregates(id, period: .day, from: today.addingDays(-38), to: today)) ?? []
        }
        let sleepSamples = (try? await services.store.samples(.sleep, from: today.addingDays(-14).date(cal), to: today.addingDays(1).date(cal))) ?? []
        let priority = services.settings.sourcePriority.preferring(services.settings.preferredSources[.sleep])
        let nights = SleepMerger.nights(sleepSamples, priority: priority, calendar: cal)
        let rings = try? await services.provider.activityRings(days: 1, calendar: cal)[today]
        if services.todayScores.isEmpty { await services.refreshScores() }
        if services.consistency == nil { await services.refreshConsistency() }
        guard !Task.isCancelled else { return }

        func value(_ id: MetricID, on day: DayKey) -> Double? {
            guard let m = MetricRegistry.type(id) else { return nil }
            return rows[id]?.first { $0.day == day }?.value(for: m.dailyStatistic)
        }
        func newest(_ id: MetricID) -> Double? {
            guard let m = MetricRegistry.type(id) else { return nil }
            return rows[id]?.max { $0.day < $1.day }?.value(for: m.dailyStatistic)
        }

        hasAnyData = rows.values.contains { !$0.isEmpty } || !nights.isEmpty
        lastNight = nights.last { $0.day == today }
        let earlier = nights.filter { $0.day < today }.map(\.asleepMinutes)
        averageSleep = earlier.count >= 3 ? earlier.reduce(0, +) / Double(earlier.count) : nil
        trends = Self.trendMetrics.compactMap { id in
            guard let m = MetricRegistry.type(id), let c = Trends.recentVsBaseline(rows[id] ?? [], metric: m, today: today) else { return nil }
            return Trend(metric: m, comparison: c)
        }
        advice = DailyAdvice.make(
            .init(recovery: GymStore.shared.recovery, readiness: services.todayScores[.readiness]?.value, steps: value(.steps, on: today),
                  stepGoal: services.stepGoal, sleepGoalMinutes: services.dailyGoal(.sleep) ?? services.settings.preferences.sleepGoalMinutes,
                  wakeTimes: nights.map(\.wakeTime)),
            calendar: cal) { minute in
                (cal.date(byAdding: .minute, value: minute, to: today.date(cal)) ?? Date()).formatted(date: .omitted, time: .shortened)
            }

        tiles = order.map { t in
            func make(_ v: Double?, goal: Double?, fallback: String = "Today") -> Tile {
                let m = MetricRegistry.type(t.metric ?? .steps)!
                return Tile(tile: t, value: Fmt.value(v, metric: m),
                            detail: goal.map { g in (v ?? 0) >= g ? "Goal reached" : "Goal \(Fmt.value(g, metric: m))" } ?? fallback,
                            progress: goal.map { g in g > 0 ? (v ?? 0) / g : 0 })
            }
            switch t {
            case .steps: return make(value(.steps, on: today) ?? 0, goal: services.stepGoal)
            case .exercise: return make(value(.exerciseTime, on: today) ?? 0, goal: services.exerciseGoal)
            case .activeCalories:
                let goal = services.dailyGoal(.activeEnergy) ?? rings.flatMap { $0.moveGoal > 0 ? $0.moveGoal : nil }
                return make(value(.activeEnergy, on: today) ?? 0, goal: goal)
            case .water: return make(value(.water, on: today) ?? 0, goal: services.dailyGoal(.water))
            case .foodCalories:
                let eaten = value(.dietaryEnergy, on: today) ?? 0, goal = services.nutritionGoal(.dietaryEnergy)
                var tile = make(eaten, goal: goal?.target)
                tile.detail = NutritionFormat.left(eaten, goal: goal) ?? "Today"
                return tile
            case .distance: return make(value(.distanceWalkingRunning, on: today) ?? 0, goal: nil)
            case .weight: return make(newest(.bodyMass), goal: nil, fallback: "Latest")
            case .heartRate:
                let resting = newest(.restingHeartRate).map { "Resting \(Fmt.value($0, metric: MetricRegistry.type(.restingHeartRate)!))" }
                return make(value(.heartRate, on: today), goal: nil, fallback: resting ?? "Average today")
            case .hrv:
                let base = services.todayScores[.readiness]?.components.first { $0.name == "HRV" }?.baseline
                return make(newest(.hrv), goal: nil, fallback: base.map { "Baseline \(Int($0.rounded())) ms" } ?? "Latest")
            case .energy:
                let r = services.todayScores[.energy]
                return Tile(tile: t, value: r?.value.map { "\(Int($0.rounded()))" } ?? "—", detail: r?.label ?? "Not enough data",
                            progress: r?.value.map { $0 / 100 })
            }
        }
        loaded = true
    }
}
