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

    /// Starts a day of a split.
    func startLive(following day: WorkoutSplit.Day) {
        guard live == nil else { return }
        add(.live(from: Date(), following: day))
    }

    /// Logs one set of a planned exercise.
    func addPlanned(_ e: GymExercise) {
        guard let w = live else { return }
        let last = finished.lazy.compactMap { $0.strength.last { $0.weightKg != nil && $0.name.caseInsensitiveCompare(e.name) == .orderedSame } }.first
        addToLive([w.nextSet(of: e, lastTime: last)])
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

    /// Ends the workout and saves it right away. A watch's recording joins it
    /// whenever it arrives. Returns a note if Apple Health refused it.
    func finishLive(services: AppServices) async -> String? {
        guard let w = live else { return nil }
        close(w)
        // The recording may be here already; then there's nothing to save.
        await refresh(services: services)
        let note = await saveToHealth(w.id, services: services)
        await services.refreshConsistency()
        return note
    }

    private func close(_ live: GymWorkout) {
        var w = live
        w.finish(at: Date())
        if w.name == GymWorkout.liveName || w.name.isEmpty { w.name = WorkoutRecorder.name(w.exercises) }
        w.activityType = WorkoutRecorder.activityType(w.exercises)
        update(w)
    }

    private func saveToHealth(_ id: UUID, services: AppServices) async -> String? {
        guard let w = logged.first(where: { $0.id == id }), w.healthKitID == nil else { return nil }
        do {
            let saved = try await WorkoutRecorder.writeToHealth(w, services: services)
            // Read it again: a rating may have been added, or the recording arrived.
            if var now = logged.first(where: { $0.id == id }), now.healthKitID == nil {
                now.healthKitID = saved
                update(now)
            } else {
                try? await services.writer.deleteWorkout(id: saved)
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

    /// Joins workouts logged live with recordings that have arrived since, and
    /// closes one that was never finished. Runs after every read of Apple Health.
    func settleSessions(services: AppServices) async {
        var forgotten: UUID?
        if let w = live, Date().timeIntervalSince(w.lastSetAt ?? w.date) > 4 * 3600 {
            if w.exercises.isEmpty { discard(w) } else { close(w); forgotten = w.id }
        }
        for w in logged where w.awaitsRecording == true {
            if let r = w.recording(in: matchable) { await merge(w, with: r, services: services) }
        }
        if let forgotten { _ = await saveToHealth(forgotten, services: services) }
    }

    // MARK: Merging

    /// Workouts within a day that this one could be joined with, nearest first.
    func mergeOptions(for w: GymWorkout) -> [GymWorkout] {
        finished.filter { w.canMerge(with: $0) && abs($0.date.timeIntervalSince(w.date)) < 86_400 }
            .sorted { abs($0.date.timeIntervalSince(w.date)) < abs($1.date.timeIntervalSince(w.date)) }
    }

    /// Joins two workouts. The result keeps the first one's id. Joining a recording
    /// removes the copy this app saved, so Apple Health doesn't count it twice.
    func merge(_ a: GymWorkout, with b: GymWorkout, services: AppServices) async {
        guard a.canMerge(with: b) else { return }
        let joined = a.merged(with: b)
        replace([a.id, b.id], with: [joined])
        guard joined.recordedElsewhere == true else { return }
        let ours = [a, b].filter { $0.recordedElsewhere != true }.compactMap(\.healthKitID)
        guard !ours.isEmpty else { return }
        for id in ours { try? await services.writer.deleteWorkout(id: id) }
        await services.didWrite(WorkoutRecorder.writtenMetrics)
        await load(services)
    }

    /// Puts back the workouts a merged one was made from.
    func separate(_ w: GymWorkout) {
        guard let parts = w.mergedFrom else { return }
        replace([w.id], with: parts.map {
            var p = $0
            // Otherwise it would be matched again straight away.
            p.awaitsRecording = nil
            // Merging removed our copy from Apple Health.
            if p.recordedElsewhere != true, let id = p.healthKitID, !isInHealth(id) { p.healthKitID = nil }
            return p
        })
    }
}
