import Foundation

extension GymWorkout {
    /// Rebuilds a workout from Apple Health. Workouts logged in this app carry
    /// their sets, so they survive a reinstall or a new phone; everything else
    /// (Watch, Strava…) is credited to the muscles that activity works.
    public init?(sample: Sample, name: String) {
        guard let info = WorkoutInfo(sample) else { return nil }
        let sets = ExerciseSet.decode(sample.metadata?[WorkoutInfo.setsKey])
        var exercises: [GymExercise] = []
        for s in sets {
            // Consecutive sets of the same thing collapse to "4 × 8".
            if let last = exercises.last, last.name == s.exercise, last.reps == s.reps, last.weightKg == s.weightKg {
                exercises[exercises.count - 1].sets += 1
            } else {
                exercises.append(GymExercise(name: s.exercise, sets: 1, reps: s.reps, weightKg: s.weightKg,
                                             muscles: ExerciseLibrary.muscles(for: s.exercise) ?? []))
            }
        }
        if exercises.isEmpty {
            exercises = [GymExercise(name: name, minutes: info.durationMinutes, distanceMeters: info.distanceMeters,
                                     muscles: GymRecovery.muscles(forActivity: info.activityType))]
        }
        self.init(date: sample.start, name: name, durationMinutes: info.durationMinutes, exercises: exercises, healthKitID: sample.id)
    }
}
