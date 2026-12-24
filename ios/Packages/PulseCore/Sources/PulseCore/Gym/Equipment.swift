import Foundation

/// What a weight was lifted with.
public enum Equipment: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case barbell, dumbbell, machine, other

    public var id: String { rawValue }

    /// The small label next to a weight.
    public var label: String? {
        switch self {
        case .barbell: return "bb"
        case .dumbbell: return "db"
        case .machine: return "m"
        case .other: return nil
        }
    }

    /// Equipment the text names outright: "db bench", "smith machine squat".
    public static func named(in text: String) -> Equipment? {
        let words = Set(text.lowercased().components(separatedBy: CharacterSet.letters.inverted))
        if !words.isDisjoint(with: ["kettlebell", "kettlebells", "kb", "band", "bands", "banded"]) { return .other }
        if !words.isDisjoint(with: ["machine", "smith", "cable", "cables"]) { return .machine }
        if !words.isDisjoint(with: ["dumbbell", "dumbbells", "dumbell", "dumbells", "db", "dbs"]) { return .dumbbell }
        if !words.isDisjoint(with: ["barbell", "barbells", "bb", "ez"]) { return .barbell }
        return nil
    }

    /// What the text names, or else what the exercise is normally done with.
    /// Nil when it's commonly done several ways, like a curl.
    public static func usual(for exercise: String) -> Equipment? {
        if let e = named(in: exercise) { return e }
        guard let name = ExerciseLibrary.find(exercise)?.name else { return nil }
        return usualByName[name]
    }

    private static let usualByName: [String: Equipment] = {
        let lists: [(Equipment, [String])] = [
            (.barbell, ["Bench press", "Incline press", "Decline press", "Close-grip bench press", "Overhead press", "Trap-bar deadlift", "Deadlift",
                        "Sumo deadlift", "Romanian deadlift", "Good morning", "Squat", "Front squat", "Overhead squat", "Hip thrust", "Skull crushers",
                        "Clean and jerk", "Push jerk", "Power clean", "Snatch"]),
            (.dumbbell, ["Arnold press", "Lateral raise", "Front raise", "Hammer curl", "Concentration curl", "Tricep kickback", "Goblet squat"]),
            (.machine, ["Chest press", "Lat pulldown", "Face pull", "Tricep pushdown", "Hack squat", "Leg press", "Leg extension", "Leg curl",
                        "Hip abduction", "Hip adduction"]),
        ]
        return Dictionary(uniqueKeysWithValues: lists.flatMap { e, names in names.map { ($0, e) } })
    }()
}
