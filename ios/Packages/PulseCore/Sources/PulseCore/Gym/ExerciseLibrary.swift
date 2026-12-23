import Foundation

/// Maps exercise names to the muscles they train. Longest phrases are
/// checked first so "reverse fly" doesn't match "fly", "leg curl" doesn't
/// match "curl", and so on.
public enum ExerciseLibrary {
    private static let table: [(String, [Muscle])] = [
        ("romanian deadlift", [.hamstrings, .glutes, .lowerBack]),
        ("rdl", [.hamstrings, .glutes, .lowerBack]),
        ("ohp", [.frontDelts, .sideDelts, .triceps]),
        ("stiff leg deadlift", [.hamstrings, .glutes, .lowerBack]),
        ("incline dumbbell press", [.upperChest, .frontDelts, .triceps]),
        ("incline bench", [.upperChest, .frontDelts, .triceps]),
        ("incline press", [.upperChest, .frontDelts, .triceps]),
        ("incline", [.upperChest, .frontDelts, .triceps]),
        ("decline bench", [.lowerChest, .triceps]),
        ("close grip bench", [.triceps, .midChest]),
        ("overhead press", [.frontDelts, .sideDelts, .triceps]),
        ("shoulder press", [.frontDelts, .sideDelts, .triceps]),
        ("military press", [.frontDelts, .sideDelts, .triceps]),
        ("arnold press", [.frontDelts, .sideDelts, .triceps]),
        ("lateral raise", [.sideDelts]),
        ("side raise", [.sideDelts]),
        ("front raise", [.frontDelts]),
        ("reverse fly", [.rearDelts, .traps]),
        ("rear delt", [.rearDelts]),
        ("face pull", [.rearDelts, .traps]),
        ("upright row", [.sideDelts, .traps]),
        ("lat pulldown", [.lats, .biceps]),
        ("pulldown", [.lats, .biceps]),
        ("pull-up", [.lats, .biceps, .forearms]),
        ("pull up", [.lats, .biceps, .forearms]),
        ("pullup", [.lats, .biceps, .forearms]),
        ("chin-up", [.lats, .biceps]),
        ("chin up", [.lats, .biceps]),
        ("chinup", [.lats, .biceps]),
        ("leg curl", [.hamstrings]),
        ("hamstring curl", [.hamstrings]),
        ("leg extension", [.quads]),
        ("leg press", [.quads, .glutes]),
        ("leg raise", [.abs]),
        ("calf raise", [.calves]),
        ("hip thrust", [.glutes, .hamstrings]),
        ("glute bridge", [.glutes]),
        ("split squat", [.quads, .glutes]),
        ("front squat", [.quads, .glutes]),
        ("hack squat", [.quads]),
        ("hammer curl", [.biceps, .forearms]),
        ("wrist curl", [.forearms]),
        ("skull crusher", [.triceps]),
        ("tricep", [.triceps]),
        ("pushdown", [.triceps]),
        ("push-up", [.midChest, .frontDelts, .triceps]),
        ("push up", [.midChest, .frontDelts, .triceps]),
        ("pushup", [.midChest, .frontDelts, .triceps]),
        ("chest press", [.midChest, .frontDelts, .triceps]),
        ("bench", [.midChest, .frontDelts, .triceps]),
        ("dip", [.lowerChest, .triceps]),
        ("pec deck", [.midChest]),
        ("fly", [.midChest]),
        ("flye", [.midChest]),
        ("deadlift", [.lowerBack, .glutes, .hamstrings, .traps, .forearms]),
        ("row", [.lats, .traps, .rearDelts, .biceps]),
        ("shrug", [.traps]),
        ("curl", [.biceps, .forearms]),
        ("squat", [.quads, .glutes]),
        ("lunge", [.quads, .glutes]),
        ("step up", [.quads, .glutes]),
        ("woodchop", [.obliques]),
        ("russian twist", [.obliques]),
        ("side plank", [.obliques]),
        ("oblique", [.obliques]),
        ("crunch", [.abs]),
        ("sit-up", [.abs]),
        ("sit up", [.abs]),
        ("situp", [.abs]),
        ("plank", [.abs, .obliques]),
        ("ab wheel", [.abs]),
        ("abs", [.abs]),
        ("bike", [.quads]),
        ("cycling", [.quads]),
        ("rower", [.lats, .quads]),
        ("rowing", [.lats, .quads]),
        ("running", [.calves]),
        ("jogging", [.calves]),
        ("run", [.calves]),
        ("ran", [.calves]),
        ("jog", [.calves]),
    ]

    /// Muscles trained by an exercise, or nil if we don't recognise it.
    public static func muscles(for exercise: String) -> [Muscle]? {
        let s = exercise.lowercased()
        for (key, muscles) in table where matches(s, key) { return muscles }
        return nil
    }

    /// Word-boundary match so "row" doesn't match "throw". Simple plurals
    /// ("rows", "dips", "curls") count. Checks every occurrence.
    private static func matches(_ s: String, _ key: String) -> Bool {
        var from = s.startIndex
        while let r = s.range(of: key, range: from..<s.endIndex) {
            from = r.upperBound
            if r.lowerBound > s.startIndex, s[s.index(before: r.lowerBound)].isLetter { continue }
            var after = s[r.upperBound...]
            if after.first == "s" { after = after.dropFirst() }
            if after.first?.isLetter != true { return true }
        }
        return false
    }

    /// Clean display name: "bench 4x8 at 185" → "Bench press".
    public static func displayName(for raw: String) -> String {
        let s = raw.lowercased()
        let names: [(String, String)] = [
            ("romanian deadlift", "Romanian deadlift"), ("rdl", "Romanian deadlift"),
            ("incline dumbbell", "Incline dumbbell press"), ("incline", "Incline press"),
            ("lat pulldown", "Lat pulldown"), ("pulldown", "Lat pulldown"),
            ("overhead press", "Overhead press"), ("ohp", "Overhead press"), ("shoulder press", "Shoulder press"),
            ("lateral raise", "Lateral raise"), ("face pull", "Face pull"), ("reverse fly", "Reverse fly"),
            ("leg press", "Leg press"), ("leg curl", "Leg curl"), ("leg extension", "Leg extension"),
            ("hip thrust", "Hip thrust"), ("calf raise", "Calf raise"), ("hammer curl", "Hammer curl"),
            ("deadlift", "Deadlift"), ("bench", "Bench press"), ("squat", "Squat"), ("row", "Row"),
            ("pull-up", "Pull-up"), ("pull up", "Pull-up"), ("pullup", "Pull-up"), ("chin", "Chin-up"),
            ("dip", "Dips"), ("curl", "Curl"), ("shrug", "Shrug"), ("pushdown", "Tricep pushdown"),
            ("push-up", "Push-ups"), ("pushup", "Push-ups"), ("lunge", "Lunges"), ("plank", "Plank"),
            ("crunch", "Crunches"), ("bike", "Stationary bike"), ("rower", "Rower"),
        ]
        for (k, v) in names where s.contains(k) { return v }
        // Fall back to the words before the first number.
        let words = raw.split(separator: " ").prefix { !$0.contains(where: \.isNumber) }
        let name = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Exercise" : name.prefix(1).uppercased() + name.dropFirst()
    }
}
