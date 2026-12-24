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

    /// Logged in the app, plus workouts from Apple Health the user added details to.
    private(set) var logged: [GymWorkout] = []
    /// From Apple Health (Watch, other apps, or this app on another device).
    private(set) var fromHealth: [GymWorkout] = []
    /// Everything, newest first, without duplicates.
    private(set) var workouts: [GymWorkout] = []
    private(set) var recovery = GymRecovery(workouts: [])
    /// Goes up whenever `workouts` changes, so other tabs know to reload.
    private(set) var revision = 0
    /// Apple Health workouts the user said they have nothing to add to.
    private var skipped: Set<String> { didSet { UserDefaults.standard.set(Array(skipped), forKey: Self.skippedKey) } }
    /// Apple Health workouts removed from this app. Other apps' workouts can't be
    /// deleted from Apple Health, so they are hidden instead.
    private var hidden: Set<String> { didSet { UserDefaults.standard.set(Array(hidden), forKey: Self.hiddenKey) } }

    private(set) var hiddenCount = 0

    private static let skippedKey = "gym.skippedDetails"
    private static let hiddenKey = "gym.hiddenWorkouts"

    @ObservationIgnored private let url: URL = {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("gym-log.json")
    }()

    private init() {
        skipped = Set(UserDefaults.standard.stringArray(forKey: Self.skippedKey) ?? [])
        hidden = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? [])
        if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([GymWorkout].self, from: data) {
            logged = list.map(Self.withCurrentMuscles)
        }
        rebuild()
    }

    /// Workouts saved by earlier versions pick up corrections to the exercise list.
    private static func withCurrentMuscles(_ w: GymWorkout) -> GymWorkout {
        var w = w
        for i in w.exercises.indices {
            let e = w.exercises[i]
            guard let m = e.isCardio ? CardioLibrary.named(e.name)?.muscles : ExerciseLibrary.muscles(for: e.name) else { continue }
            w.exercises[i].muscles = m
        }
        return w
    }

    var hasSamples: Bool { logged.contains(where: \.isSample) }

    /// Workouts from the last week that another app or device recorded and that
    /// have no details yet. Walks are left out: they're frequent and need none.
    var needingDetails: [GymWorkout] {
        let weekAgo = Date().addingTimeInterval(-7 * 86_400)
        return workouts.filter {
            $0.needsDetails && $0.date > weekAgo && $0.activityType != "walking" && !skipped.contains($0.healthKitID ?? "")
        }
    }

    // MARK: Changes

    func add(_ w: GymWorkout) {
        logged.append(w)
        save()
    }

    /// Saves changes on this device. A workout from Apple Health gets a copy here
    /// that holds the added details and takes its place in the list.
    func update(_ w: GymWorkout) {
        if let i = logged.firstIndex(where: { $0.id == w.id }) { logged[i] = w } else { logged.append(w) }
        save()
    }

    /// Saves an edited workout. If this app wrote it to Apple Health, that entry
    /// is replaced so both match. (Apple Health entries can't be edited.)
    func saveEdits(_ edited: GymWorkout, services: AppServices) async {
        var w = edited
        let old = workouts.first { $0.id == w.id }
        let recordChanged = old?.date != w.date || old?.durationMinutes != w.durationMinutes || old?.exercises != w.exercises
        let ours = w.healthKitID != nil && w.recordedElsewhere != true && !w.isSample
        if ours, recordChanged, let newID = try? await WorkoutRecorder.writeToHealth(w, services: services) {
            for id in w.allHealthIDs { try? await services.writer.deleteWorkout(id: id) }
            w.healthKitID = newID
            // The originals it was merged from are no longer in Apple Health.
            w.duplicateIDs = nil
            w.mergedFrom = nil
            update(w)
            await services.didWrite(WorkoutRecorder.writtenMetrics)
        } else {
            update(w)
        }
        await refresh(services: services)
    }

    /// Swaps workouts for others in one step, for merging and separating.
    func replace(_ ids: Set<UUID>, with new: [GymWorkout]) {
        logged.removeAll { ids.contains($0.id) }
        logged += new
        save()
    }

    /// Drops a workout that was started but never used.
    func discard(_ w: GymWorkout) { replace([w.id], with: []) }

    /// Removes a workout here, and from Apple Health if this app saved it there.
    /// Returns a note for the user if Apple Health kept its copy unexpectedly.
    func remove(_ w: GymWorkout, services: AppServices) async -> String? {
        logged.removeAll { $0.id == w.id }
        let ids = w.isSample ? [] : w.allHealthIDs
        // Hide first so it leaves the list right away.
        hidden.formUnion(ids)
        save()
        guard !ids.isEmpty else { return nil }
        var deleted: Set<String> = []
        for id in ids where (try? await services.writer.deleteWorkout(id: id)) != nil { deleted.insert(id) }
        if !deleted.isEmpty {
            await services.didWrite(WorkoutRecorder.writtenMetrics)
            await refresh(services: services)
            // Keep hiding any the local copy of Apple Health hasn't dropped yet.
            hidden.subtract(deleted.subtracting(fromHealth.flatMap(\.allHealthIDs)))
            rebuild()
        }
        await services.refreshConsistency()
        return w.recordedElsewhere != true && deleted.isEmpty
            ? "Apple Health didn't let \(PulseKitConfig.appName) delete its copy, so the workout is only hidden here. You can delete it in the Health app."
            : nil
    }

    func unhideAll() {
        hidden = []
        rebuild()
    }

    func skipDetails(_ w: GymWorkout) {
        if let id = w.healthKitID { skipped.insert(id) }
    }

    func removeSamples() {
        logged.removeAll(where: \.isSample)
        save()
    }

    func eraseAll() {
        logged = []
        fromHealth = []
        recordings = []
        skipped = []
        hidden = []
        try? FileManager.default.removeItem(at: url)
        rebuild()
    }

    /// Pulls in recent workouts from the local copy of Apple Health.
    func refresh(services: AppServices) async {
        guard await load(services) else { return }
        await settleSessions(services: services)
    }

    /// Other apps' and devices' recordings on their own. In `fromHealth` one can be
    /// folded together with the copy this app saved.
    @ObservationIgnored private var recordings: [GymWorkout] = []

    /// Recordings a live workout could have been part of, with any details added here.
    var matchable: [GymWorkout] {
        recordings.filter { hidden.isDisjoint(with: $0.allHealthIDs) }.map { r in
            logged.first { !Set($0.allHealthIDs).isDisjoint(with: r.allHealthIDs) && $0.recordedElsewhere == true } ?? r
        }
    }

    func isInHealth(_ id: String) -> Bool { fromHealth.contains { $0.allHealthIDs.contains(id) } }

    @discardableResult
    func load(_ services: AppServices) async -> Bool {
        let now = Date()
        guard let samples = try? await services.store.samples(.workout, from: now.addingTimeInterval(-60 * 86_400), to: now) else { return false }
        let bundle = Bundle.main.bundleIdentifier ?? ""
        func workouts(_ list: [Sample]) -> [GymWorkout] {
            WorkoutMerger.merge(list, priority: services.settings.sourcePriority).compactMap { s in
                GymWorkout(sample: s, name: WorkoutStyle.name(WorkoutInfo(s)?.activityType ?? "other"), ownBundle: bundle)
            }
        }
        fromHealth = workouts(samples)
        recordings = workouts(samples.filter { bundle.isEmpty || !$0.source.bundleId.hasPrefix(bundle) })
        rebuild()
        return true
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
        let known = hidden.union(logged.flatMap(\.allHealthIDs))
        // One with no sets yet isn't a workout, and mustn't count for a streak.
        let mine = logged.filter { !($0.isLive && $0.exercises.isEmpty) }.map { w -> GymWorkout in
            let ids = Set(w.allHealthIDs)
            // A merged workout has several ids; its main one is the recording.
            let main = w.healthKitID.flatMap { id in fromHealth.first { $0.allHealthIDs.contains(id) } }
            guard !ids.isEmpty, let h = main ?? fromHealth.first(where: { !ids.isDisjoint(with: $0.allHealthIDs) }) else { return w }
            var full = w
            full.takeStats(from: h)
            return full
        }
        let next = (mine + fromHealth.filter { known.isDisjoint(with: $0.allHealthIDs) }).sorted { $0.date > $1.date }
        hiddenCount = fromHealth.filter { !hidden.isDisjoint(with: $0.allHealthIDs) }.count
        // Recovery moves on with time even when nothing new was logged.
        let now = GymRecovery(workouts: next)
        if next != workouts || now.statuses != recovery.statuses { revision += 1 }
        if next != workouts { workouts = next }
        recovery = now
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
                                         GymExercise(name: "Run", minutes: 27, distanceMeters: 5000, muscles: CardioLibrary.muscles(forActivity: "running"))]),
            day(52, "Push day", 58, [ex("Bench press", 4, 8, 185), ex("Incline dumbbell press", 3, 10, 60), ex("Overhead press", 4, 8, 95),
                                     ex("Lateral raise", 3, 15, 20), ex("Rope pushdown", 3, 12, 50)]),
            day(124, "Leg day", 72, [ex("Back squat", 5, 5, 225), ex("Romanian deadlift", 4, 8, 185), ex("Hip thrust", 3, 10, 225),
                                     ex("Calf raise", 4, 15, 135)]),
        ]
        save()
    }
}
