import Foundation

/// Reads the ways people write down a workout: "bench 4x8 at 185",
/// "185x8x4", "3 sets of squats at 225 for 5 reps", "50 push ups", "plank 2 min",
/// "135x10 155x8 185x5", "ran 3 miles in 27:30".
///
/// It works by taking the parts it understands out of the text one at a time
/// (rest times, then sets and reps, then weight), so a number is never used twice.
enum WorkoutTextParser {
    private static let unit = #"(kgs?|kilos?|kilograms?|lbs?|pounds?)"#
    private static let number = #"(\d+(?:\.\d+)?)"#

    /// One group of identical sets.
    private struct Sets {
        var sets = 1
        var reps: Int?
        var hold: Int?
        var weight: (value: Double, unit: String?)?
    }

    // MARK: Entry points

    static func exercises(_ raw: String, imperial: Bool) -> [GymExercise] {
        let text = tidy(raw)
        if let both = superset(text, imperial: imperial) { return both }

        let known = ExerciseLibrary.find(text)
        var rest = text
        if let c = cardio(text, known: known) { return [c] }
        var groups = takeSets(&rest)
        if groups.isEmpty {
            guard let known, let one = withoutSets(&rest, known) else { return [] }
            groups = [one]
        }
        let shared = takeWeight(&rest)
        guard let name = known?.name ?? fallbackName(rest) else { return [] }
        return groups.map { g in
            var g = g
            // "12x3 at 100": with the weight given separately, the big number is reps.
            if let s = shared, let w = g.weight, w.unit == nil, g.sets == 1, let r = g.reps {
                g.weight = s
                if r <= 6 { g.reps = Int(w.value); g.sets = r } else { g.sets = Int(w.value) }
            }
            // Nobody writes "plank 3x60" for 60 repetitions.
            if g.hold == nil, let r = g.reps, r >= 15, ExerciseLibrary.isHold(name) { g.hold = r; g.reps = nil }
            let w = g.weight ?? shared
            let kg = w.map { QuickLogParser.kilograms($0.value, unit: $0.unit, imperial: imperial) }
            return GymExercise(name: name, sets: min(max(g.sets, 1), 99), reps: g.reps, weightKg: kg.flatMap { $0 > 0 && $0 <= 1000 ? $0 : nil },
                               holdSeconds: g.hold, equipment: Equipment.named(in: text), muscles: known?.muscles ?? [])
        }
    }

    /// Does this text say sets and reps outright?
    static func hasSets(_ raw: String) -> Bool {
        var t = tidy(raw)
        return !takeSets(&t).isEmpty
    }

    /// Nothing worth reading, like "90s rest".
    static func isNoise(_ raw: String) -> Bool { !tidy(raw).contains { $0.isLetter || $0.isNumber } }

    /// "…, 155x8, 185x5" carries on from the exercise before it, and "…, 225 lb"
    /// gives its weight. Returns what should replace that last exercise.
    static func continuation(_ raw: String, of last: GymExercise, imperial: Bool) -> [GymExercise]? {
        let t = tidy(raw)
        let words = t.replacingOccurrences(of: #"\b(?:x|at|for|sets?|reps?|then|and|"# + unit.dropFirst().dropLast() + #")\b|[\d.@\s-]|\dx|x\d"#,
                                           with: "", options: .regularExpression)
        guard words.replacingOccurrences(of: "x", with: "").isEmpty, !last.isCardio else { return nil }
        let more = exercises("\(last.name) \(t)", imperial: imperial)
        if !more.isEmpty {
            return [last] + more.map { e in var e = e; e.name = last.name; e.muscles = last.muscles; e.equipment = last.equipment; return e }
        }
        guard last.weightKg == nil, let g = QuickLogParser.match("^(?:at|@)?\\s*" + number + "\\s*" + unit + "?$", t),
              let v = g[1].flatMap(Double.init) else { return nil }
        var e = last
        e.weightKg = QuickLogParser.kilograms(v, unit: g[2], imperial: imperial)
        return [e]
    }

    // MARK: Steps

    /// Lower case, one kind of "x", and without numbers that aren't sets, reps or weight.
    private static func tidy(_ raw: String) -> String {
        var s = raw.lowercased().replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: "*", with: "x")
        for p in [#"\brpe\s*\d+(?:\.\d+)?"#, #"\d+(?:\.\d+)?\s*%"#, #"\b\d/\d\b"#, #"\d+\s*(?:-?\s*degrees?|°)"#,
                  #"\d+(?:\.\d+)?\s*(?:s|secs?|seconds?|m|mins?|minutes?)\s*(?:of\s*)?(?:rest|breaks?)\b"#, #"\brest(?:ed|ing)?\s*\d+\s*(?:s|secs?|seconds?|m|mins?|minutes?)\b"#] {
            s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression)
        }
        return s
    }

    /// Finds a pattern, removes it from the text and returns its groups.
    private static func take(_ pattern: String, _ s: inout String) -> [String?]? {
        guard let g = QuickLogParser.match(pattern, s), let whole = g[0], let r = s.range(of: whole) else { return nil }
        s.replaceSubrange(r, with: " | ")
        return g
    }

    private static func takeSets(_ s: inout String) -> [Sets] {
        // 4x8x185, 185x8x4, 3x10x60kg
        if let g = take(#"(?<![\d.])"# + number + #"\s*"# + unit + #"?\s*x\s*(\d{1,3})\s*x\s*"# + number + #"\s*"# + unit + #"?(?![\d.])"#, &s),
           let a = g[1].flatMap(Double.init), let reps = g[3].flatMap({ Int($0) }), let c = g[4].flatMap(Double.init) {
            let weightFirst = g[2] != nil || (g[5] == nil && a > 10 && c <= 10)
            return [weightFirst ? Sets(sets: Int(c), reps: reps, weight: (a, g[2])) : Sets(sets: Int(a), reps: reps, weight: (c, g[5]))]
        }
        // 4x8, 3x60 sec, 135x10 (weight x reps), 5x225lb (reps x weight). There can be several.
        var out: [Sets] = []
        let pair = #"(?<![\d.])"# + number + #"\s*"# + unit + #"?\s*x\s*(\d{1,4}(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d{1,3})?(?:\s*"# + unit
            + #"\b|(s)\b|\s*(secs?|seconds?|mins?|minutes?)\b)?(?![\d.])"#
        while let g = take(pair, &s) {
            guard let a = g[1].flatMap(Double.init), let b = g[3].flatMap(Double.init), a > 0, b > 0 else { continue }
            if g[4] != nil {
                out.append(Sets(reps: Int(a), weight: (b, g[4])))
            } else if g[5] != nil || g[6] != nil {
                out.append(Sets(sets: Int(a), hold: Int(b * (g[6]?.hasPrefix("m") == true ? 60 : 1))))
            } else if g[2] != nil || a > 12 || a != a.rounded() {
                out.append(Sets(reps: Int(b), weight: (a, g[2])))
            } else {
                out.append(Sets(sets: Int(a), reps: Int(b)))
            }
        }
        if !out.isEmpty { return out }

        // 3 sets of 10, 4 sets 8 reps, 3 sets of squats for 5 reps
        guard let n = QuickLogParser.match(#"(?<![\d.])(\d{1,2})\s*sets?\b"#, s)?[1].flatMap({ Int($0) }), n > 0 else { return [] }
        if let g = take(#"(?<![\d.])\d{1,2}\s*sets?\s*(?:of|x)?\s*(\d{1,3})(?:\s*(?:-|–|to)\s*\d{1,3})?(?![\d.]|\s*"# + unit + #"\b)\s*(secs?\b|seconds?\b|mins?\b|minutes?\b|reps?\b)?"#, &s),
           let r = g[1].flatMap({ Int($0) }), r > 0 {
            let u = g[3] ?? ""
            if u.hasPrefix("s") || u.hasPrefix("m") { return [Sets(sets: n, hold: r * (u.hasPrefix("m") ? 60 : 1))] }
            if r <= 100 || u.hasPrefix("r") { return [Sets(sets: n, reps: r)] }
            return [Sets(sets: n, weight: (Double(r), nil))]
        }
        _ = take(#"(?<![\d.])\d{1,2}\s*sets?\b"#, &s)
        let reps = take(#"(?<![\d.])(\d{1,3})\s*(?:reps?|times)\b"#, &s)?[1].flatMap { Int($0) }
        return [Sets(sets: n, reps: reps)]
    }

    /// "plank 2 min", "50 push ups", "pull ups 10", "bench 185 for 5 reps".
    private static func withoutSets(_ s: inout String, _ known: ExerciseLibrary.Entry) -> Sets? {
        if let g = take(#"(?<![\d.])(\d{1,3})\s*(?:reps?|times)\b"#, &s), let r = g[1].flatMap({ Int($0) }), r > 0 { return Sets(reps: r) }
        // From here on the text must be only about this exercise: "chips and dip 3" is food.
        guard ExerciseLibrary.isOnly(known, in: s) else { return nil }
        if let g = take(#"(?<![\d.])(\d{1,3})\s*(s|secs?|seconds?|mins?|minutes?)\b"#, &s), let t = g[1].flatMap({ Int($0) }), t > 0 {
            return Sets(hold: t * (g[2]?.hasPrefix("m") == true ? 60 : 1))
        }
        let before = QuickLogParser.match(#"^\D*?(?<![\d.])(\d{1,3})\s+[a-z].*s\b"#, s)?[1]
        let after = QuickLogParser.match(#"[a-z]\s+(\d{1,3})\s*$"#, s)?[1]
        guard let r = (ExerciseLibrary.isBodyweight(known.name) ? before ?? after : ExerciseLibrary.canBeBodyweight(known.name) ? before : nil).flatMap({ Int($0) }),
              r > 0, r <= 500 else { return nil }
        s = s.replacingOccurrences(of: #"\d+"#, with: " ", options: .regularExpression)
        return Sets(reps: r)
    }

    private static func takeWeight(_ s: inout String) -> (value: Double, unit: String?)? {
        if let g = take(#"(?<![\d.])"# + number + #"\s*-?"# + unit + #"\b"#, &s), let v = g[1].flatMap(Double.init) { return (v, g[2]) }
        let notWeight = #"(?![\d.]|\s*(?:s|secs?|seconds?|m|mins?|minutes?|h|hours?|reps?|sets?|plates?|x|:|km|miles?)\b)"#
        if let g = take(#"(?:\bat|@|\bwith|\busing|\bweight|\+)\s*"# + number + #"(?:'?s\b)?"# + notWeight, &s), let v = g[1].flatMap(Double.init) { return (v, nil) }
        // A lone number that's left over: "bench 185 4x8", "curl 3x10 30".
        let left = numbers(in: s, followedBy: #"(?:'?s\b)?"# + notWeight)
        guard left.count == 1, let v = left.first else { return nil }
        s = s.replacingOccurrences(of: #"\d+(?:\.\d+)?(?:'?s\b)?"#, with: " ", options: .regularExpression)
        return (v, nil)
    }

    private static func numbers(in s: String, followedBy tail: String) -> [Double] {
        guard let re = try? NSRegularExpression(pattern: #"(?<![\d.])"# + number + tail) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            Range(m.range(at: 1), in: s).flatMap { Double(s[$0]) }
        }
    }

    /// "curls and pushdowns 3x12" is both, with the same sets.
    private static func superset(_ s: String, imperial: Bool) -> [GymExercise]? {
        guard let r = s.range(of: #"\s+(?:and|&|\+)\s+"#, options: .regularExpression) else { return nil }
        let first = String(s[..<r.lowerBound]), second = String(s[r.upperBound...])
        guard !first.contains(where: \.isNumber), let a = ExerciseLibrary.find(first), let b = ExerciseLibrary.find(second),
              a.name != b.name, let whole = ExerciseLibrary.find(s), whole.name == a.name || whole.name == b.name,
              ExerciseLibrary.isOnly(a, in: first) else { return nil }
        let done = exercises(second, imperial: imperial)
        guard !done.isEmpty else { return nil }
        return done.map { e in var e = e; e.id = UUID(); e.name = a.name; e.muscles = a.muscles; e.equipment = Equipment.named(in: first); return e } + done
    }

    // MARK: Cardio

    private static func cardio(_ s: String, known: ExerciseLibrary.Entry?) -> GymExercise? {
        guard let k = CardioLibrary.find(s) else { return nil }
        // "Farmer's walk" and "mountain climbers" are exercises; "row 20 min" and "jump rope" are cardio.
        if let known, !known.isLoose, !["Row", "Jump rope"].contains(known.name) { return nil }
        // Repeats: 6x400m, 8 x 30 sec
        if let g = QuickLogParser.match(#"(?<![\d.])(\d{1,2})\s*x\s*"# + number + #"\s*(m|met(?:er|re)s?|yds?|yards?|km|k|mi|miles?|secs?|seconds?|mins?|minutes?)\b"#, s),
           let n = g[1].flatMap(Double.init), let each = g[2].flatMap(Double.init), let u = g[3] {
            let one = "\(each) \(u == "m" ? "meters" : u)"
            if let d = distance(one) { return GymExercise(name: k.name, distanceMeters: d * n, muscles: k.muscles) }
            if let t = minutes(one, clock: false) { return GymExercise(name: k.name, minutes: t * n, muscles: k.muscles) }
        }
        var t = s
        if hasSets(t) { return nil }
        let d = distance(t)
        if d != nil { t = t.replacingOccurrences(of: distancePattern, with: " ", options: .regularExpression) }
        let min = minutes(t, clock: true)
        guard min != nil || d != nil else { return nil }
        return GymExercise(name: k.name, minutes: min, distanceMeters: d, muscles: k.muscles)
    }

    static func minutes(_ s: String, clock: Bool) -> Double? {
        var total = 0.0
        if clock, let g = QuickLogParser.match(#"\b(\d{1,3}):(\d{2})(?::(\d{2}))?\b(?!\s*(?:am|pm))"#, s),
           let a = g[1].flatMap(Double.init), let b = g[2].flatMap(Double.init) {
            // 27:30 is minutes and seconds; 1:05:00 has hours.
            total = g[3].flatMap(Double.init).map { a * 60 + b + $0 / 60 } ?? a + b / 60
        } else {
            if QuickLogParser.match(#"\bhalf an? hour\b|\bhalf hour\b"#, s) != nil { total += 30 }
            else if QuickLogParser.match(#"\ban hour\b"#, s) != nil { total += 60 }
            if let h = QuickLogParser.match(number + #"\s*(?:hours?|hrs?|h)(?:\b|(?=\d))"#, s)?[1].flatMap(Double.init) { total += h * 60 }
            if let m = QuickLogParser.match(number + #"\s*(?:minutes?|mins?|m)\b"#, s)?[1].flatMap(Double.init) { total += m }
            if let x = QuickLogParser.match(number + #"\s*(?:seconds?|secs?)\b"#, s)?[1].flatMap(Double.init) { total += x / 60 }
        }
        return total > 0 && total <= 1440 ? total : nil
    }

    /// A bare "m" is meters from 200 up ("2000m row") and minutes below ("30m run").
    private static let distancePattern =
        #"(?<![\d.:])(\d+(?:\.\d+)?)\s*(km|kms|kilomet(?:er|re)s?|k|mi|miles?|met(?:er|re)s?|yds?|yards?)\b|(?<![\d.:])([2-9]\d{2}|\d{4,5})\s*m\b"#

    static func distance(_ s: String) -> Double? {
        guard let g = QuickLogParser.match(distancePattern, s) else { return nil }
        let m: Double
        if let v = g[3].flatMap(Double.init) {
            m = v
        } else {
            guard let v = g[1].flatMap(Double.init), let u = g[2] else { return nil }
            m = u.hasPrefix("k") ? v * 1000 : u.hasPrefix("met") ? v : u.hasPrefix("y") ? v * 0.9144 : v * 1609.344
        }
        return (1...500_000).contains(m) ? m : nil
    }

    // MARK: Names

    /// For exercises we don't know: whatever words are left.
    private static func fallbackName(_ s: String) -> String? {
        let skip: Set<String> = ["at", "with", "for", "of", "using", "set", "sets", "rep", "reps", "x", "lb", "lbs", "kg", "kgs", "pounds", "each", "per",
                                 "side", "leg", "arm", "then", "and", "did", "i", "my", "the", "a", "s", "weight"]
        let words = s.components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'-")).inverted)
            .filter { !$0.isEmpty && !skip.contains($0) && $0 != "-" }
        let name = words.joined(separator: " ")
        return name.isEmpty ? nil : name.prefix(1).uppercased() + name.dropFirst()
    }
}
