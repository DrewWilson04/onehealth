import Foundation
import Observation
import PulseCore
import PulseKit

/// Workouts for the Gym tab. Apple Health is the shared record; this file adds
/// the detail it can't hold (names, muscles, cardio pieces) on this device.
@MainActor
@Observable
final class GymStore {
    static let shared = GymStore()

    /// Logged in the app, newest first.
    private(set) var logged: [GymWorkout] = []
    /// From Apple Health (Watch, other apps, or this app on another device).
    private(set) var fromHealth: [GymWorkout] = []
    /// Everything, newest first, without duplicates.
    private(set) var workouts: [GymWorkout] = []
    private(set) var recovery = GymRecovery(workouts: [])

    @ObservationIgnored private let url: URL = {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("gym-log.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([GymWorkout].self, from: data) { logged = list }
        rebuild()
    }

    var hasSamples: Bool { logged.contains(where: \.isSample) }

    // MARK: Changes

    func add(_ w: GymWorkout) {
        logged.append(w)
        save()
    }

    func delete(_ w: GymWorkout) {
        logged.removeAll { $0.id == w.id }
        save()
    }

    func removeSamples() {
        logged.removeAll(where: \.isSample)
        save()
    }

    func eraseAll() {
        logged = []
        fromHealth = []
        try? FileManager.default.removeItem(at: url)
        rebuild()
    }

    /// Pulls in recent workouts from the local copy of Apple Health.
    func refresh(services: AppServices) async {
        let now = Date()
        guard let samples = try? await services.store.samples(.workout, from: now.addingTimeInterval(-60 * 86_400), to: now) else { return }
        let merged = WorkoutMerger.merge(samples, priority: services.settings.sourcePriority)
        let next = merged.compactMap { s in GymWorkout(sample: s, name: WorkoutStyle.name(WorkoutInfo(s)?.activityType ?? "other")) }
        // Ids are new each time, so compare what matters before touching the UI.
        if next.map(\.healthKitID) != fromHealth.map(\.healthKitID) { fromHealth = next }
        rebuild()
    }

    private func save() {
        rebuild()
        guard let data = try? JSONEncoder().encode(logged) else { return }
        // Readable after the first unlock so a background refresh can count today's workout.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Health information stays out of iCloud backups.
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }

    private func rebuild() {
        let known = Set(logged.compactMap(\.healthKitID))
        workouts = (logged + fromHealth.filter { !known.contains($0.healthKitID ?? "") }).sorted { $0.date > $1.date }
        recovery = GymRecovery(workouts: workouts)
    }

    // MARK: Example data

    /// A realistic week, so the tab can be explored before logging anything.
    /// Marked as sample: never saved to Apple Health, never counts for streaks.
    func loadSampleWeek(now: Date = Date()) {
        func ex(_ name: String, _ sets: Int, _ reps: Int?, _ lb: Double?) -> GymExercise {
            GymExercise(name: name, sets: sets, reps: reps, weightKg: lb.map { $0 * 0.45359237 }, muscles: ExerciseLibrary.muscles(for: name) ?? [])
        }
        func day(_ hoursAgo: Double, _ name: String, _ minutes: Double, _ exercises: [GymExercise]) -> GymWorkout {
            GymWorkout(date: now.addingTimeInterval(-hoursAgo * 3600), name: name, durationMinutes: minutes, exercises: exercises, isSample: true)
        }
        logged += [
            day(4, "Pull day", 52, [ex("Lat pulldown", 4, 10, 140), ex("Barbell row", 3, 8, 155), ex("Face pull", 3, 15, 50),
                                    ex("Reverse fly", 3, 12, 20), ex("Barbell curl", 3, 10, 65)]),
            day(28, "Core and run", 48, [ex("Hanging leg raise", 3, 12, nil), ex("Cable woodchop", 3, 12, 40),
                                         GymExercise(name: "Run", minutes: 27, distanceMeters: 5000, muscles: [.calves])]),
            day(52, "Push day", 58, [ex("Bench press", 4, 8, 185), ex("Incline dumbbell press", 3, 10, 60), ex("Overhead press", 4, 8, 95),
                                     ex("Lateral raise", 3, 15, 20), ex("Rope pushdown", 3, 12, 50)]),
            day(124, "Leg day", 72, [ex("Back squat", 5, 5, 225), ex("Romanian deadlift", 4, 8, 185), ex("Hip thrust", 3, 10, 225),
                                     ex("Calf raise", 4, 15, 135)]),
        ]
        save()
    }
}
