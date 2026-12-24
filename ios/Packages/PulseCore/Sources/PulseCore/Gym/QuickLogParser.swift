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
    /// `continuing`: the last thing done in a workout being added to, so "185x8"
    /// or "same again" needs no name.
    public static func parse(_ text: String, imperial: Bool, continuing: GymExercise? = nil) -> QuickLog {
        var out = QuickLog()
        for seg in segments(text) where !WorkoutTextParser.isNoise(seg) {
            let found = WorkoutTextParser.exercises(seg, imperial: imperial)
            // "Bench 3x10 weight 185" is a lift, not a weigh-in.
            if !found.isEmpty, WorkoutTextParser.hasSets(seg) {
                out.exercises += found
            } else if let kg = bodyWeight(seg, imperial: imperial) {
                out.bodyWeightKg = kg
            } else if let ml = water(seg) {
                out.waterML = (out.waterML ?? 0) + ml
            } else if !found.isEmpty {
                out.exercises += found
            } else if let last = out.exercises.last, let more = WorkoutTextParser.continuation(seg, of: last, imperial: imperial) {
                out.exercises.removeLast()
                out.exercises += more
            } else if out.exercises.isEmpty, let before = continuing, let more = carryOn(seg, from: before, imperial: imperial) {
                out.exercises += more
            } else {
                out.unrecognized.append(seg)
            }
        }
        return out
    }

    private static func carryOn(_ seg: String, from last: GymExercise, imperial: Bool) -> [GymExercise]? {
        if match(#"^(?:the )?(?:same(?: again| thing| set)?|again|repeat|(?:another|one more)(?: set| one)?)$"#, seg) != nil {
            var e = last
            e.id = UUID()
            e.sets = 1
            return [e]
        }
        guard let all = WorkoutTextParser.continuation(seg, of: last, imperial: imperial), all.count > 1 else { return nil }
        // "8 reps" after a set at 185 means 185 again.
        return all.dropFirst().map { e in
            var e = e
            e.weightKg = e.weightKg ?? last.weightKg
            return e
        }
    }

    // MARK: Splitting

    private static func segments(_ text: String) -> [String] {
        // "1,500 m" is one number, not two items.
        let joined = text.replacingOccurrences(of: #"(?<![\dx×])(\d{1,2}),(\d{3})(?=\s*(?:m|met(?:er|re)s?|ml|y|yds?|yards?)\b)"#, with: "$1$2",
                                               options: [.regularExpression, .caseInsensitive])
        var parts = [joined]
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
        bodyWeight(s, imperial: true) != nil || water(s) != nil || !WorkoutTextParser.exercises(s, imperial: true).isEmpty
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

    // MARK: Helpers

    static func kilograms(_ v: Double, unit: String?, imperial: Bool) -> Double {
        let isKg = unit.map { $0.lowercased().hasPrefix("k") } ?? !imperial
        return isKg ? v : v * 0.45359237
    }

    private static func value(_ s: String) -> Double? {
        let words = ["a": 1.0, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8]
        return Double(s) ?? words[s.lowercased()]
    }

    /// Case-insensitive regex; returns capture groups (nil where unmatched).
    static func match(_ pattern: String, _ s: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }
}
