import Foundation
import PulseCore
import PulseKit

/// Turns exercises into an Apple Health workout. Used when logging and editing.
@MainActor
enum WorkoutRecorder {
    /// Metrics to read back after writing or deleting a workout.
    static let writtenMetrics: [MetricID] = [.workout, .activeEnergy, .distanceWalkingRunning, .distanceCycling, .distanceSwimming]

    /// About 2.5 minutes a set, including rest, plus any cardio.
    static func estimatedMinutes(_ exercises: [GymExercise]) -> Double {
        let sets = exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets }
        let cardio = exercises.filter(\.isCardio).reduce(0.0) { $0 + ($1.minutes ?? 30) }
        return max(1, Double(sets) * 2.5 + cardio)
    }

    /// Saves the workout and returns its Apple Health id.
    static func writeToHealth(_ w: GymWorkout, services: AppServices) async throws -> String {
        let minutes = w.durationMinutes ?? estimatedMinutes(w.exercises)
        let sets = w.strength.flatMap { e in
            (0..<e.sets).map { _ in ExerciseSet(exercise: e.name, reps: e.reps ?? 0, weightKg: e.weightKg, durationSeconds: e.holdSeconds.map(Double.init),
                                               equipment: e.equipment) }
        }
        let distance = w.cardio.compactMap(\.distanceMeters).reduce(0, +)
        return try await services.writer.logWorkout(
            activityType: activityType(w.exercises), start: w.date, durationMinutes: minutes, energyKcal: w.energyKcal,
            distanceMeters: w.strength.isEmpty ? distance : nil, sets: sets)
    }

    static func activityType(_ exercises: [GymExercise]) -> String {
        guard exercises.allSatisfy(\.isCardio), let first = exercises.first else { return "traditionalStrengthTraining" }
        return CardioLibrary.named(first.name)?.activityType ?? "other"
    }

    /// "Strength Training" becomes "Chest day" once we know what it was. A name
    /// the user chose stays.
    static func betterName(for w: GymWorkout, was old: GymWorkout) -> String {
        let generic = w.name == old.name && w.name == WorkoutStyle.name(old.activityType ?? "") && old.strength.isEmpty && !w.strength.isEmpty
        return w.name.isEmpty || generic ? name(w.exercises) : w.name
    }

    /// "Chest day", "Upper body", "Run"…
    static func name(_ exercises: [GymExercise]) -> String {
        let strength = exercises.filter { !$0.isCardio }
        guard !strength.isEmpty else { return exercises.map(\.name).joined(separator: " and ") }
        var groups: [MuscleGroup] = []
        for g in strength.compactMap({ $0.muscles.first?.group }) where !groups.contains(g) { groups.append(g) }
        switch groups.count {
        case 0: return "Strength workout"
        case 1: return "\(groups[0].name) day"
        case 2: return "\(groups[0].name) and \(groups[1].name.lowercased())"
        default: return groups.contains(.legs) ? "Full body" : "Upper body"
        }
    }
}
