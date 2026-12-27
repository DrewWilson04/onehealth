import Foundation

/// A training plan: named days, each with exercises. Ready-made ones come with
/// the app; the user's own are kept on the device. `author` is for splits shared
/// by other people, once there is a server for them.
public struct WorkoutSplit: Codable, Hashable, Sendable, Identifiable {
    public struct Day: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var exercises: [GymExercise]
        public init(id: UUID = UUID(), name: String, exercises: [GymExercise] = []) {
            self.id = id
            self.name = name
            self.exercises = exercises
        }
        public var setCount: Int { exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets } }
    }

    public var id: String
    public var name: String
    public var about: String?
    public var days: [Day]
    public var author: String?
    /// The split this one was copied from.
    public var basedOn: String?

    public init(id: String = UUID().uuidString, name: String, about: String? = nil, days: [Day], author: String? = nil, basedOn: String? = nil) {
        self.id = id
        self.name = name
        self.about = about
        self.days = days
        self.author = author
        self.basedOn = basedOn
    }

    /// The user's own copy, which they can change.
    public func copy() -> WorkoutSplit {
        var s = self
        s.id = UUID().uuidString
        s.basedOn = id
        return s
    }

    /// Without empty days, unnamed exercises or stray spaces. Nil if nothing is left.
    public func cleaned() -> WorkoutSplit? {
        var s = self
        s.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.name.isEmpty { s.name = "My split" }
        s.days = days.enumerated().compactMap { i, d in
            var d = d
            d.exercises = d.exercises.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            d.name = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if d.name.isEmpty { d.name = "Day \(i + 1)" }
            return d.exercises.isEmpty ? nil : d
        }
        return s.days.isEmpty ? nil : s
    }

    /// Reads "Bench press 4x8, squats". A name on its own gets 3 sets of 10.
    public static func exercises(from text: String, imperial: Bool) -> (found: [GymExercise], unread: [String]) {
        var found: [GymExercise] = [], unread: [String] = []
        for part in text.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map({ $0.trimmingCharacters(in: .whitespaces) }) where !part.isEmpty {
            if part.contains(where: \.isNumber) {
                let log = QuickLogParser.parse(part, imperial: imperial)
                if log.exercises.isEmpty { unread.append(part) } else { found += log.exercises }
            } else if let e = ExerciseLibrary.find(part) {
                found.append(planned(e.name))
            } else if let c = CardioLibrary.all.first(where: { $0.name.caseInsensitiveCompare(part) == .orderedSame }) {
                found.append(GymExercise(name: c.name, minutes: 20, muscles: c.muscles))
            } else {
                found.append(GymExercise(name: part.prefix(1).uppercased() + part.dropFirst(), sets: 3, reps: 10, muscles: []))
            }
        }
        return (found, unread)
    }

    private static func planned(_ name: String, _ sets: Int = 3, _ reps: Int = 10) -> GymExercise {
        let hold = ExerciseLibrary.isHold(name)
        return GymExercise(name: name, sets: sets, reps: hold ? nil : reps, holdSeconds: hold ? 45 : nil, muscles: ExerciseLibrary.muscles(for: name) ?? [])
    }

    // MARK: Ready-made

    public static let readyMade: [WorkoutSplit] = {
        func day(_ key: Int, _ name: String, _ list: [(String, Int, Int)]) -> Day {
            // Fixed ids, so a day is the same one after the app restarts.
            Day(id: UUID(uuidString: String(format: "5B117000-0000-4000-8000-%012d", key))!, name: name, exercises: list.map { planned($0.0, $0.1, $0.2) })
        }
        return [
            WorkoutSplit(id: "ready.ppl", name: "Push, pull, legs", about: "3 or 6 days a week. The classic: each day trains muscles that work together.", days: [
                day(1, "Push", [("Bench press", 4, 8), ("Overhead press", 3, 8), ("Incline press", 3, 10), ("Lateral raise", 3, 15), ("Tricep pushdown", 3, 12)]),
                day(2, "Pull", [("Deadlift", 3, 5), ("Lat pulldown", 4, 10), ("Barbell row", 3, 8), ("Face pull", 3, 15), ("Curl", 3, 12)]),
                day(3, "Legs", [("Squat", 4, 8), ("Romanian deadlift", 3, 10), ("Leg press", 3, 12), ("Leg curl", 3, 12), ("Calf raise", 4, 15)]),
            ]),
            WorkoutSplit(id: "ready.upperlower", name: "Upper, lower", about: "4 days a week. Every muscle twice, with rest days in between.", days: [
                day(11, "Upper A", [("Bench press", 4, 6), ("Barbell row", 4, 8), ("Overhead press", 3, 8), ("Lat pulldown", 3, 10), ("Curl", 3, 12)]),
                day(12, "Lower A", [("Squat", 4, 6), ("Romanian deadlift", 3, 8), ("Leg press", 3, 12), ("Calf raise", 4, 12), ("Plank", 3, 0)]),
                day(13, "Upper B", [("Incline press", 4, 8), ("Pull-ups", 4, 8), ("Lateral raise", 3, 15), ("Reverse fly", 3, 15), ("Tricep pushdown", 3, 12)]),
                day(14, "Lower B", [("Deadlift", 3, 5), ("Lunges", 3, 10), ("Leg curl", 3, 12), ("Hip thrust", 3, 10), ("Hanging leg raise", 3, 12)]),
            ]),
            WorkoutSplit(id: "ready.fullbody", name: "Full body", about: "3 days a week. A good place to start, or for busy weeks.", days: [
                day(21, "Full body A", [("Squat", 3, 8), ("Bench press", 3, 8), ("Barbell row", 3, 10), ("Plank", 3, 0)]),
                day(22, "Full body B", [("Deadlift", 3, 5), ("Overhead press", 3, 8), ("Lat pulldown", 3, 10), ("Lunges", 3, 10)]),
                day(23, "Full body C", [("Leg press", 3, 12), ("Incline press", 3, 10), ("Pull-ups", 3, 8), ("Hip thrust", 3, 10)]),
            ]),
            WorkoutSplit(id: "ready.bodypart", name: "One muscle a day", about: "5 days a week. A lot of work for one area, then a week to recover.", days: [
                day(31, "Chest", [("Bench press", 4, 8), ("Incline press", 3, 10), ("Dips", 3, 10), ("Push-ups", 3, 15)]),
                day(32, "Back", [("Deadlift", 3, 5), ("Pull-ups", 4, 8), ("Barbell row", 4, 8), ("Lat pulldown", 3, 12)]),
                day(33, "Shoulders", [("Overhead press", 4, 8), ("Lateral raise", 4, 15), ("Reverse fly", 3, 15), ("Shrugs", 3, 12)]),
                day(34, "Legs", [("Squat", 4, 8), ("Leg press", 3, 12), ("Leg curl", 3, 12), ("Calf raise", 4, 15)]),
                day(35, "Arms", [("Curl", 4, 10), ("Tricep pushdown", 4, 10), ("Hammer curl", 3, 12), ("Skull crushers", 3, 10)]),
            ]),
        ]
    }()
}

/// Following a day of a split during a workout.
extension GymWorkout {
    public static func live(from date: Date, following day: WorkoutSplit.Day) -> GymWorkout {
        var w = live(from: date)
        if !day.name.isEmpty { w.name = day.name }
        w.plan = day.exercises
        return w
    }

    /// Sets of a planned exercise done so far, at any weight.
    public func setsDone(_ planned: GymExercise) -> Int {
        let same = exercises.filter { $0.name.caseInsensitiveCompare(planned.name) == .orderedSame }
        return planned.isCardio ? min(1, same.count) : same.reduce(0) { $0 + $1.sets }
    }

    /// One set of a planned exercise, at the weight used a moment ago, else the
    /// planned one, else the last time's.
    public func nextSet(of planned: GymExercise, lastTime: GymExercise?) -> GymExercise {
        var e = planned
        e.id = UUID()
        guard !planned.isCardio else { return e }
        e.sets = 1
        let now = exercises.last { $0.name.caseInsensitiveCompare(planned.name) == .orderedSame && $0.weightKg != nil }
        guard let from = now ?? (planned.weightKg != nil ? planned : lastTime) else { return e }
        e.weightKg = from.weightKg
        e.equipment = from.equipment ?? planned.equipment
        return e
    }
}

extension GymWorkout {
    /// What this workout tells `LiveReadiness`. Unrated lifting counts as a middling
    /// effort, because heart rate stays low between sets. Other unrated workouts go
    /// by heart rate when there is any.
    public var effortSession: EffortSession? {
        guard !isSample, !isLive else { return nil }
        let lifting = !strength.isEmpty || activityType?.localizedCaseInsensitiveContains("strengthTraining") == true
        let minutes = durationMinutes ?? max(10, Double(setCount) * 2.5)
        return EffortSession(start: date, end: date.addingTimeInterval(minutes * 60),
                             effort: rating.map { Double($0) * 10 / Double(Self.maxRating) } ?? (lifting ? 5 : 3), isGuess: rating == nil && !lifting)
    }
}
