import Foundation

extension GymWorkout {
    /// Rebuilds a workout from Apple Health. Workouts logged in this app carry
    /// their sets, so they survive a reinstall or a new phone; everything else
    /// (Watch, Strava…) is credited to the muscles that activity works.
    /// `ownBundle`: this app's bundle id, to tell our workouts from other apps'.
    public init?(sample: Sample, name: String, ownBundle: String) {
        guard let info = WorkoutInfo(sample) else { return nil }
        let sets = ExerciseSet.decode(sample.metadata?[WorkoutInfo.setsKey])
        var exercises: [GymExercise] = []
        for s in sets {
            // Consecutive sets of the same thing collapse to "4 × 8".
            if let last = exercises.last, last.name == s.exercise, last.weightKg == s.weightKg, last.equipment == s.equipment,
               (last.reps ?? 0) == s.reps, last.holdSeconds == s.durationSeconds.map({ Int($0) }) {
                exercises[exercises.count - 1].sets += 1
            } else {
                exercises.append(GymExercise(name: s.exercise, sets: 1, reps: s.reps > 0 ? s.reps : nil, weightKg: s.weightKg,
                                             holdSeconds: s.durationSeconds.map { Int($0) }, equipment: s.equipment,
                                             muscles: ExerciseLibrary.muscles(for: s.exercise) ?? []))
            }
        }
        if exercises.isEmpty {
            exercises = [GymExercise(name: name, minutes: info.durationMinutes, distanceMeters: info.distanceMeters,
                                     muscles: GymRecovery.muscles(forActivity: info.activityType))]
        }
        // The same Apple Health workout keeps the same ids every time it's read.
        let id = UUID(uuidString: sample.id) ?? UUID()
        for i in exercises.indices { exercises[i].id = id.offset(by: i + 1) }
        self.init(id: id, date: sample.start, name: name, durationMinutes: info.durationMinutes, exercises: exercises,
                  healthKitID: sample.id, activityType: info.activityType)
        energyKcal = info.energyKcal
        averageHeartRate = info.averageHeartRate
        sourceName = sample.source.name
        recordedElsewhere = sets.isEmpty && !(sample.source.bundleId.hasPrefix(ownBundle) && !ownBundle.isEmpty)
        let merged = (sample.metadata?[WorkoutInfo.mergedFromKey] ?? "").split(separator: ",").map(String.init)
        duplicateIDs = merged.isEmpty ? nil : merged
    }
}

extension UUID {
    /// A stable id derived from this one.
    func offset(by n: Int) -> UUID {
        var b = uuid
        b.14 ^= UInt8(truncatingIfNeeded: n >> 8)
        b.15 ^= UInt8(truncatingIfNeeded: n)
        return UUID(uuid: b)
    }
}
