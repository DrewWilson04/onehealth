import Foundation

/// Logging sets while training, and joining them with a watch's recording.
extension GymWorkout {
    public var isLive: Bool { inProgress == true }

    /// Starts a workout that sets are added to as they're done.
    public static func live(from date: Date) -> GymWorkout {
        var w = GymWorkout(date: date, name: liveName, exercises: [])
        w.inProgress = true
        return w
    }

    /// Stands in until the exercises (or the user) give it a name.
    public static let liveName = "Workout"

    /// What "185x8" on its own carries on from.
    public var lastExercise: GymExercise? {
        strength.first { $0.id == lastExerciseID } ?? strength.last
    }

    /// "Strength Training, 52 min" stands in for a recording with no exercises yet.
    public func isPlaceholder(_ e: GymExercise) -> Bool {
        recordedElsewhere == true && e.isCardio && e.muscles.isEmpty && e.distanceMeters == nil
    }

    /// Where the movement a new set belongs to ends, if it was already done.
    /// "db bench" and "bench" are different; not naming the equipment matches either.
    public func movementIndex(for new: GymExercise) -> Int? {
        guard !new.isCardio else { return nil }
        return exercises.lastIndex {
            !$0.isCardio && $0.name.caseInsensitiveCompare(new.name) == .orderedSame
                && (new.equipment == nil || new.equipment == $0.shownEquipment)
        }
    }

    /// Adds sets. The same movement stays together: an identical set raises its
    /// count, a different weight or rep count goes right below it. Anything else
    /// joins the end of the workout.
    public mutating func add(_ new: [GymExercise], at date: Date) {
        guard !new.isEmpty else { return }
        exercises.removeAll(where: isPlaceholder)
        for var e in new {
            guard let i = movementIndex(for: e) else {
                exercises.append(e)
                if !e.isCardio { lastExerciseID = e.id }
                continue
            }
            let same = exercises[i]
            e.name = same.name
            e.equipment = e.equipment ?? same.equipment
            e.muscles = same.muscles
            if same.reps == e.reps, same.holdSeconds == e.holdSeconds, Self.sameWeight(same.weightKg, e.weightKg) {
                exercises[i].sets += e.sets
                lastExerciseID = same.id
            } else {
                exercises.insert(e, at: i + 1)
                lastExerciseID = e.id
            }
        }
        lastSetAt = max(date, lastSetAt ?? date)
    }

    private static func sameWeight(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a - b) < 0.05
    }

    /// Ends a live workout. Finishing long after the last set doesn't count the gap.
    public mutating func finish(at now: Date, awaitsRecording: Bool) {
        let last = lastSetAt ?? date
        let end = now.timeIntervalSince(last) > 20 * 60 ? last.addingTimeInterval(3 * 60) : now
        durationMinutes = max(1, end.timeIntervalSince(date) / 60)
        inProgress = nil
        self.awaitsRecording = awaitsRecording ? true : nil
    }

    // MARK: Matching a recording

    /// How much of these sets (0…1) was done during a recording. Ten minutes either
    /// side are allowed, because watches are started late and stopped early.
    func share(during r: GymWorkout) -> Double {
        let slack = 600.0
        let end = max(lastSetAt ?? date.addingTimeInterval((durationMinutes ?? 1) * 60), date.addingTimeInterval(60))
        let from = r.date.addingTimeInterval(-slack)
        let to = r.date.addingTimeInterval((r.durationMinutes ?? 0) * 60 + slack)
        return max(0, min(end, to).timeIntervalSince(max(date, from))) / end.timeIntervalSince(date)
    }

    /// The watch recording these sets were done in, if one is clearly the same workout.
    public func recording(in all: [GymWorkout]) -> GymWorkout? {
        let options = all.filter {
            $0.id != id && $0.recordedElsewhere == true && !$0.isSample && !$0.isLive && $0.strength.isEmpty && share(during: $0) >= 0.5
        }
        return options.max {
            let a = share(during: $0), b = share(during: $1)
            return a == b ? ($0.durationMinutes ?? 0) < ($1.durationMinutes ?? 0) : a < b
        }
    }

    /// Two recordings can't be joined: each has its own time, calories and heart rate.
    public func canMerge(with o: GymWorkout) -> Bool {
        id != o.id && !isSample && !o.isSample && !isLive && !o.isLive && !(recordedElsewhere == true && o.recordedElsewhere == true)
    }

    /// One workout from two: sets from both, and time, calories and heart rate
    /// from the recording. Keeps this workout's id, and both originals for `mergedFrom`.
    public func merged(with o: GymWorkout) -> GymWorkout {
        let recording = recordedElsewhere == true ? self : o
        let log = recordedElsewhere == true ? o : self
        var w = log
        w.id = id
        w.add(recording.exercises.filter { !recording.isPlaceholder($0) }, at: log.lastSetAt ?? log.date)
        w.lastSetAt = log.lastSetAt
        if log.strength.isEmpty, !recording.strength.isEmpty { w.name = recording.name }
        w.rating = log.rating ?? recording.rating
        let notes = [log.notes, recording.notes].compactMap { $0 }.filter { !$0.isEmpty }
        w.notes = notes.isEmpty ? nil : notes.joined(separator: "\n")
        w.healthKitID = recording.healthKitID ?? log.healthKitID
        let others = (recording.allHealthIDs + log.allHealthIDs).filter { $0 != w.healthKitID }
        w.duplicateIDs = others.isEmpty ? nil : others
        if recording.recordedElsewhere == true {
            w.date = recording.date
            w.durationMinutes = recording.durationMinutes ?? log.durationMinutes
            w.activityType = recording.activityType ?? log.activityType
        } else {
            // Two workouts logged by hand: both lengths, without counting an overlap twice.
            let a = log.durationMinutes ?? 0, b = recording.durationMinutes ?? 0
            let start = min(log.date, recording.date)
            let end = max(log.date.addingTimeInterval(a * 60), recording.date.addingTimeInterval(b * 60))
            w.date = start
            w.durationMinutes = min(a + b, end.timeIntervalSince(start) / 60)
        }
        w.energyKcal = recording.energyKcal ?? log.energyKcal
        w.averageHeartRate = recording.averageHeartRate ?? log.averageHeartRate
        w.sourceName = recording.sourceName ?? log.sourceName
        w.recordedElsewhere = recording.recordedElsewhere ?? log.recordedElsewhere
        w.awaitsRecording = recording.recordedElsewhere == true ? nil : log.awaitsRecording
        w.mergedFrom = [self, o]
        return w
    }
}
