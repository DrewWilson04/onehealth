import Foundation
import PulseCore
import PulseKit

/// Logging during a workout, and joining it with a watch's recording afterwards.
extension GymStore {
    /// The workout sets are being added to now.
    var live: GymWorkout? { logged.first(where: \.isLive) }
    /// `workouts` without the one still in progress.
    var finished: [GymWorkout] { workouts.filter { !$0.isLive } }

    /// The last workout, if it ended recently enough that a forgotten set is likely.
    var justFinished: GymWorkout? {
        let cutoff = Date().addingTimeInterval(-3 * 3600)
        return finished.first {
            let end = $0.date.addingTimeInterval(($0.durationMinutes ?? 0) * 60)
            return !$0.isSample && max(end, $0.lastSetAt ?? end) > cutoff
        }
    }

    func startLive(at date: Date = Date()) {
        guard live == nil else { return }
        add(.live(from: date))
    }

    /// Adds sets to the workout in progress, starting one if needed.
    func addToLive(_ exercises: [GymExercise]) {
        let now = Date()
        // Sets are typed after they're done, so the workout began before now.
        startLive(at: now.addingTimeInterval(-WorkoutRecorder.estimatedMinutes(exercises) * 60))
        guard var w = live else { return }
        w.add(exercises, at: now)
        update(w)
    }

    /// Adds sets to a finished workout, and to its Apple Health entry if it's ours.
    func add(_ exercises: [GymExercise], to id: UUID, services: AppServices) async {
        guard let old = workouts.first(where: { $0.id == id }) else { return }
        var w = old
        let end = old.lastSetAt ?? old.date.addingTimeInterval((old.durationMinutes ?? 0) * 60)
        w.add(exercises, at: end)
        w.name = WorkoutRecorder.betterName(for: w, was: old)
        await saveEdits(w, services: services)
    }

    /// Ends the workout. With a watch, it waits here for the recording, so Apple
    /// Health doesn't get the same workout twice. Returns a note if saving failed.
    func finishLive(watch: Bool, services: AppServices) async -> String? {
        guard var w = live else { return nil }
        w.finish(at: Date(), awaitsRecording: watch)
        if w.name == GymWorkout.liveName || w.name.isEmpty { w.name = WorkoutRecorder.name(w.exercises) }
        w.activityType = WorkoutRecorder.activityType(w.exercises)
        update(w)
        var note: String?
        if watch { await refresh(services: services) } else { note = await saveToHealth(w.id, services: services) }
        await services.refreshConsistency()
        return note
    }

    /// Stops waiting for a recording and saves the workout to Apple Health.
    func saveToHealth(_ id: UUID, services: AppServices) async -> String? {
        guard var w = logged.first(where: { $0.id == id }), w.healthKitID == nil else { return nil }
        w.awaitsRecording = nil
        update(w)
        do {
            let saved = try await WorkoutRecorder.writeToHealth(w, services: services)
            // Read it again: a rating or note may have been added meanwhile.
            if var now = logged.first(where: { $0.id == id }) {
                now.healthKitID = saved
                update(now)
            }
            await services.didWrite(WorkoutRecorder.writtenMetrics)
            await refresh(services: services)
        } catch HealthWriteError.notAuthorized {
            // Saving workouts to Health is off: keep it in the app only.
        } catch {
            return "It's saved in \(PulseKitConfig.appName), but not in Apple Health. \(error.localizedDescription)"
        }
        return nil
    }

    /// Joins finished workouts with recordings that have arrived, and closes one
    /// that was never finished. Runs after every read of Apple Health.
    func settleSessions() {
        if var w = live, Date().timeIntervalSince(w.lastSetAt ?? w.date) > 4 * 3600 {
            if w.exercises.isEmpty {
                discard(w)
            } else {
                w.finish(at: Date(), awaitsRecording: true)
                if w.name == GymWorkout.liveName { w.name = WorkoutRecorder.name(w.exercises) }
                w.activityType = WorkoutRecorder.activityType(w.exercises)
                update(w)
            }
        }
        for w in logged where w.awaitsRecording == true {
            if let r = w.recording(in: workouts) { merge(w, with: r) }
        }
    }

    // MARK: Merging

    /// Workouts within a day that this one could be joined with, nearest first.
    func mergeOptions(for w: GymWorkout) -> [GymWorkout] {
        finished.filter { w.canMerge(with: $0) && abs($0.date.timeIntervalSince(w.date)) < 86_400 }
            .sorted { abs($0.date.timeIntervalSince(w.date)) < abs($1.date.timeIntervalSince(w.date)) }
    }

    /// Joins two workouts. The result keeps the first one's id.
    func merge(_ a: GymWorkout, with b: GymWorkout) {
        guard a.canMerge(with: b) else { return }
        replace([a.id, b.id], with: [a.merged(with: b)])
    }

    /// Puts back the workouts a merged one was made from.
    func separate(_ w: GymWorkout) {
        guard let parts = w.mergedFrom else { return }
        replace([w.id], with: parts.map {
            var p = $0
            // Otherwise it would be matched again straight away.
            p.awaitsRecording = nil
            return p
        })
    }
}
