import Foundation

/// What a free-text entry ("Bench 4x8 at 185, then 20 min on the bike")
/// contains. Runs on-device with plain rules, so it works on every iPhone.
public struct QuickLog: Sendable, Hashable {
    public var exercises: [GymExercise] = []
    public var waterML: Double?
    public var bodyWeightKg: Double?
    /// Text that isn't a workout, drink or weight — most likely food.
    public var unrecognized: [String] = []

    public init() {}
    public var isEmpty: Bool { exercises.isEmpty && waterML == nil && bodyWeightKg == nil }
}

public enum QuickLogParser {
    /// `imperial`: how to read a bare number like "at 185".
    public static func parse(_ text: String, imperial: Bool) -> QuickLog {
        var out = QuickLog()
        for seg in segments(text) {
            if let kg = bodyWeight(seg, imperial: imperial) {
                out.bodyWeightKg = kg
            } else if let ml = water(seg) {
                out.waterML = (out.waterML ?? 0) + ml
            } else if let e = exercise(seg, imperial: imperial) {
                out.exercises.append(e)
            } else {
                out.unrecognized.append(seg)
            }
        }
        return out
    }

    // MARK: Splitting

    private static func segments(_ text: String) -> [String] {
        var parts = [text]
        for sep in [",", ";", "\n", " then "] {
            parts = parts.flatMap { split($0, sep) }
        }
        // Split on "and" only when both sides stand on their own, so
        // "burrito and a Coke" stays together.
        parts = parts.flatMap { p -> [String] in
            let halves = split(p, " and ")
            return halves.count > 1 && halves.allSatisfy(standsAlone) ? halves : [p]
        }
        return parts.map(clean).filter { !$0.isEmpty }
    }

    private static func split(_ s: String, _ sep: String) -> [String] {
        var out: [String] = [], from = s.startIndex
        while let r = s.range(of: sep, options: .caseInsensitive, range: from..<s.endIndex) {
            out.append(String(s[from..<r.lowerBound]))
            from = r.upperBound
        }
        out.append(String(s[from...]))
        return out
    }

    private static func standsAlone(_ s: String) -> Bool {
        bodyWeight(s, imperial: true) != nil || water(s) != nil || exercise(s, imperial: true) != nil
    }

    private static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        for lead in ["then ", "and ", "i "] where t.lowercased().hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        return t
    }

    // MARK: Pieces

    static func bodyWeight(_ s: String, imperial: Bool) -> Double? {
        guard let g = match(#"\b(?:weigh|weighed|weight|weighing)\b\D{0,20}(\d+(?:\.\d+)?)\s*(kg|kilos?|lbs?|pounds?)?"#, s),
              let v = g[1].flatMap(Double.init) else { return nil }
        let kg = kilograms(v, unit: g[2], imperial: imperial)
        return (20...400).contains(kg) ? kg : nil
    }

    static func water(_ s: String) -> Double? {
        guard match(#"\bwater\b"#, s) != nil else { return nil }
        let number = #"(\d+(?:\.\d+)?|an?|one|two|three|four|five|six|seven|eight)"#
        guard let g = match(#"\b"# + number + #"\s*(fl\.? ?oz|oz|ounces?|ml|millilit(?:er|re)s?|l|lit(?:er|re)s?|glass(?:es)?|cups?|bottles?)\b"#, s),
              let n = g[1].flatMap(value), let unit = g[2]?.lowercased() else { return nil }
        let each: Double
        if unit.hasPrefix("ml") || unit.hasPrefix("milli") { each = 1 }
        else if unit.hasPrefix("l") { each = 1000 }
        else if unit.hasPrefix("glass") || unit.hasPrefix("cup") { each = 240 }
        else if unit.hasPrefix("bottle") { each = 500 }
        else { each = 29.5735295625 }
        let ml = n * each
        return (1...10_000).contains(ml) ? ml : nil
    }

    static func exercise(_ s: String, imperial: Bool) -> GymExercise? {
        let muscles = ExerciseLibrary.muscles(for: s)
        // "4x8", "4 × 8", "3 sets of 10"
        let setsReps = match(#"(\d{1,2})\s*(?:x|×|sets? of)\s*(\d{1,3})"#, s)
        if let g = setsReps, let sets = g[1].flatMap({ Int($0) }), let reps = g[2].flatMap({ Int($0) }), sets > 0, reps > 0 {
            var kg: Double?
            if let w = match(#"(?:\bat|@|\bwith|\bof)\s*(\d+(?:\.\d+)?)\s*(kg|kilos?|lbs?|pounds?)?s?\b(?!\s*(?:min|reps|sets))"#, afterSets(s)),
               let v = w[1].flatMap(Double.init) {
                kg = kilograms(v, unit: w[2], imperial: imperial)
            } else if let w = match(#"(\d+(?:\.\d+)?)\s*(kg|kilos?|lbs?|pounds?)\b"#, s), let v = w[1].flatMap(Double.init) {
                kg = kilograms(v, unit: w[2], imperial: imperial)
            }
            return GymExercise(name: ExerciseLibrary.displayName(for: s), sets: sets, reps: reps, weightKg: kg, muscles: muscles ?? [])
        }
        return cardio(s)
    }

    private static func cardio(_ s: String) -> GymExercise? {
        let kinds: [(String, String, [Muscle])] = [
            (#"\b(?:ran|run|running|jog|jogged|jogging|treadmill)\b"#, "Run", [.calves]),
            (#"\b(?:bike|biked|biking|cycled|cycling|spin)\b"#, "Bike", [.quads]),
            (#"\b(?:rower|rowed|rowing)\b"#, "Rowing", [.lats, .quads]),
            (#"\b(?:walk|walked|walking)\b"#, "Walk", []),
            (#"\b(?:swim|swam|swimming)\b"#, "Swim", [.lats]),
            (#"\b(?:elliptical)\b"#, "Elliptical", []),
        ]
        guard let k = kinds.first(where: { match($0.0, s) != nil }) else { return nil }
        let min = minutes(s), dist = distance(s)
        guard min != nil || dist != nil else { return nil }
        return GymExercise(name: k.1, minutes: min, distanceMeters: dist, muscles: k.2)
    }

    static func minutes(_ s: String) -> Double? {
        var total = 0.0
        if let g = match(#"(\d+(?:\.\d+)?)\s*(?:hours?|hrs?|h)\b"#, s), let h = g[1].flatMap(Double.init) { total += h * 60 }
        if let g = match(#"(\d+(?:\.\d+)?)\s*(?:minutes?|mins?|m)\b"#, s), let m = g[1].flatMap(Double.init) { total += m }
        return total > 0 && total <= 1440 ? total : nil
    }

    static func distance(_ s: String) -> Double? {
        guard let g = match(#"(\d+(?:\.\d+)?)\s*(km|kilomet(?:er|re)s?|k|mi|miles?)\b"#, s),
              let v = g[1].flatMap(Double.init), let u = g[2]?.lowercased() else { return nil }
        let m = v * (u.hasPrefix("m") ? 1609.344 : 1000)
        return (1...500_000).contains(m) ? m : nil
    }

    // MARK: Helpers

    /// Everything after the "4x8" part, so "3 sets of 10" isn't read as a 10 lb weight.
    private static func afterSets(_ s: String) -> String {
        guard let r = s.range(of: #"\d{1,2}\s*(?:x|×|sets? of)\s*\d{1,3}"#, options: [.regularExpression, .caseInsensitive]) else { return s }
        return String(s[r.upperBound...])
    }

    private static func kilograms(_ v: Double, unit: String?, imperial: Bool) -> Double {
        let isKg = unit.map { $0.lowercased().hasPrefix("k") } ?? !imperial
        return isKg ? v : v * 0.45359237
    }

    private static func value(_ s: String) -> Double? {
        let words = ["a": 1.0, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8]
        return Double(s) ?? words[s.lowercased()]
    }

    /// Case-insensitive regex; returns capture groups (nil where unmatched).
    private static func match(_ pattern: String, _ s: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }
}
