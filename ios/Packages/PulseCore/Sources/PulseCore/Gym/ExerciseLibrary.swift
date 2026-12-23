import Foundation

/// Known exercises: what to call them and which muscles they train.
///
/// The longest name that fits wins, so "incline curl" is a curl and not an
/// incline press. Checked against the public-domain Free Exercise DB
/// (github.com/yuhonas/free-exercise-db); see `ExerciseLibraryTests`.
public enum ExerciseLibrary {
    public struct Entry: Sendable {
        public let name: String
        /// The first one is the main target; the rest help.
        public let muscles: [Muscle]
        /// Everything it's known as, normalized.
        let keys: [String]
        /// Only an ambiguous word matched, like "bench" or "incline".
        var isLoose = false

        fileprivate init(_ name: String, _ muscles: [Muscle], _ aliases: String = "") {
            self.name = name
            self.muscles = muscles
            keys = [ExerciseLibrary.normalize(name)] + aliases.components(separatedBy: ", ").filter { !$0.isEmpty }
        }
    }

    public static let all: [Entry] = [
        // Chest
        Entry("Bench press", [.midChest, .frontDelts, .triceps], "neck press, guillotine press, bench, barbell bench, dumbbell bench, db bench, flat bench, flat press, floor press"),
        Entry("Incline press", [.upperChest, .frontDelts, .triceps], "incline, incline bench press, incline bench, incline barbell, incline chest press, incline smith"),
        Entry("Incline dumbbell press", [.upperChest, .frontDelts, .triceps], "incline dumbbell bench press, incline dumbbell, incline db, incline dumbbell bench"),
        Entry("Decline press", [.lowerChest, .triceps, .frontDelts], "decline bench press, decline bench, decline dumbbell, decline chest press"),
        Entry("Close-grip bench press", [.triceps, .midChest, .frontDelts], "close grip bench, close grip press, close grip dumbbell press"),
        Entry("Chest press", [.midChest, .frontDelts, .triceps], "machine press, svend press"),
        Entry("Chest fly", [.midChest, .frontDelts], "cable iron cross, fly, flye, flies, cable fly, cable crossover, crossover, pec deck, pec fly, butterfly"),
        Entry("Incline fly", [.upperChest, .frontDelts], "incline flye, incline flies, low to high fly, low cable fly"),
        Entry("Decline fly", [.lowerChest], "decline flye, decline flies, high to low fly, high cable fly"),
        Entry("Push-ups", [.midChest, .triceps, .frontDelts], "push up, pushup, press up, decline push up, clap push up"),
        Entry("Incline push-ups", [.lowerChest, .triceps, .frontDelts], "incline push up, incline pushup"),
        Entry("Diamond push-ups", [.triceps, .midChest, .frontDelts], "diamond push up, diamond pushup, close grip push up, close grip pushup"),
        Entry("Pike push-ups", [.frontDelts, .triceps], "pike push up, pike pushup, handstand push up, handstand pushup"),
        Entry("Dips", [.lowerChest, .triceps, .frontDelts], "dip, chest dip, parallel bar dip"),
        Entry("Bench dips", [.triceps, .frontDelts], "bench dip, tricep dip, triceps dip, chair dip"),
        Entry("Dumbbell pullover", [.lats, .midChest, .triceps], "pullover, pull over"),
        // Shoulders
        Entry("Overhead press", [.frontDelts, .sideDelts, .triceps], "ohp, military press, strict press, push press, standing press, behind the neck press, press behind neck, behind neck press, kettlebell press, bradford press, cuban press, see saw press, seesaw press, circus bell, log lift, z press, landmine press, log press"),
        Entry("Shoulder press", [.frontDelts, .sideDelts, .triceps], "shoulder military press, seated press, seated dumbbell press, machine shoulder press, dumbbell shoulder press, db shoulder press"),
        Entry("Arnold press", [.frontDelts, .sideDelts, .triceps], "arnold"),
        Entry("Lateral raise", [.sideDelts], "side raise, deltoid raise, delt raise, dumbbell raise, iron cross, crucifix, lat raise, side lateral, side delt raise"),
        Entry("Front raise", [.frontDelts], "scaption, shoulder raise, front delt raise, plate raise"),
        Entry("Reverse fly", [.rearDelts, .traps], "reverse flye, reverse flies, rear delt, rear fly, bent over fly, bent over raise, bent over lateral raise, bent over dumbbell raise, reverse pec deck, rear lateral raise, reverse machine fly, band pull apart, pull apart, back flye, back fly"),
        Entry("Face pull", [.rearDelts, .traps], "facepull"),
        Entry("Upright row", [.sideDelts, .traps], "upright barbell row, upright cable row, upright dumbbell row"),
        Entry("External rotation", [.rearDelts], "internal rotation, rotator cuff"),
        // Back
        Entry("Lat pulldown", [.lats, .biceps], "pulldown, pull down, lat pull, straight arm pulldown"),
        Entry("Scapular pull-ups", [.traps, .lats], "scap pull up"),
        Entry("Pull-ups", [.lats, .biceps, .forearms], "rope climb, pull up, pullup, muscle up"),
        Entry("Chin-ups", [.lats, .biceps], "chin up, chinup, chin"),
        Entry("Barbell row", [.lats, .traps, .rearDelts, .biceps], "bent over barbell row, bent over row, pendlay row, bb row, yates row, bent row"),
        Entry("Dumbbell row", [.lats, .traps, .rearDelts, .biceps], "db row, one arm row, single arm row, renegade row, kettlebell row, chest supported row, incline row, seal row"),
        Entry("Cable row", [.lats, .traps, .rearDelts, .biceps], "seated row, seated cable row, low row"),
        Entry("Row", [.lats, .traps, .rearDelts, .biceps], "t bar row, tbar row, sled row, incline bench row, incline bench pull, inverted row, body row, landmine row, high row"),
        Entry("Shrugs", [.traps, .forearms], "snatch shrug, clean shrug, shrug"),
        Entry("Trap-bar deadlift", [.quads, .glutes, .hamstrings, .lowerBack, .traps], "hex bar deadlift, trap bar dead lift, car deadlift, farmers deadlift"),
        Entry("Deadlift", [.lowerBack, .glutes, .hamstrings, .quads, .traps, .forearms], "dead lift, conventional deadlift, rack pull, deficit deadlift"),
        Entry("Sumo deadlift", [.glutes, .quads, .hamstrings, .lowerBack], "sumo dead lift"),
        Entry("Romanian deadlift", [.hamstrings, .glutes, .lowerBack], "rdl, stiff leg deadlift, stiff legged deadlift, straight leg deadlift, single leg deadlift, one leg deadlift, one legged deadlift, single legged deadlift, romanian dead lift"),
        Entry("Good morning", [.hamstrings, .lowerBack, .glutes], "good mornings"),
        Entry("Back extension", [.lowerBack, .glutes, .hamstrings], "hyperextension, hyper extension, reverse hyper, superman"),
        Entry("Farmer's carry", [.forearms, .traps, .abs], "farmer carry, farmers walk, farmer walk, suitcase carry, rickshaw carry, loaded carry"),
        Entry("Yoke walk", [.quads, .glutes, .traps], "yoke carry"),
        Entry("Dead hang", [.forearms, .lats]),
        // Arms
        Entry("Curl", [.biceps, .forearms], "bicep curl, biceps curl, dumbbell curl, barbell curl, cable curl, ez bar curl, ez curl, spider curl, machine curl, drag curl, incline curl, incline dumbbell curl, curl machine"),
        Entry("Preacher curl", [.biceps]),
        Entry("Concentration curl", [.biceps]),
        Entry("Hammer curl", [.biceps, .forearms], "rope curl, cross body curl"),
        Entry("Reverse curl", [.forearms, .biceps]),
        Entry("Wrist curl", [.forearms], "pronation, supination, finger curl, plate pinch, wrist rotation, wrist roller, grip trainer, gripper, wrist extension"),
        Entry("Tricep pushdown", [.triceps], "pushdown, push down, pressdown, press down, rope pushdown, tricep, triceps, tricep pressdown"),
        Entry("Tricep extension", [.triceps], "tricep press, triceps press, triceps extension, tate press, board press, pin press"),
        Entry("Overhead tricep extension", [.triceps], "overhead triceps extension, overhead extension, french press, overhead tricep, overhead triceps"),
        Entry("Skull crushers", [.triceps], "skull crusher, skullcrusher, lying tricep extension, lying triceps extension, nose breaker, jm press"),
        Entry("Tricep kickback", [.triceps], "triceps kickback, dumbbell kickback, kickback"),
        // Legs
        Entry("Squat", [.quads, .glutes], "back squat, box squat, pause squat, smith squat, bodyweight squat, air squat, squat jump, jump squat, split jump, broad jump, long jump, pistol squat"),
        Entry("Wall sit", [.quads, .glutes], "wall squat"),
        Entry("Front squat", [.quads, .glutes]),
        Entry("Goblet squat", [.quads, .glutes]),
        Entry("Hack squat", [.quads, .glutes]),
        Entry("Overhead squat", [.quads, .glutes, .frontDelts]),
        Entry("Bulgarian split squat", [.quads, .glutes], "split squat, bulgarian"),
        Entry("Leg press", [.quads, .glutes, .hamstrings], "sled press"),
        Entry("Leg extension", [.quads], "leg extensions, quad extension, knee extension, sissy squat"),
        Entry("Leg curl", [.hamstrings], "hamstring curl, ham curl, hamstring slide, nordic curl, lying leg curl, seated leg curl, glute ham raise, nordic"),
        Entry("Lunges", [.quads, .glutes, .hamstrings], "lunge, walking lunge, reverse lunge, curtsy lunge"),
        Entry("Step-ups", [.quads, .glutes], "step up, stepup, box jump, box step"),
        Entry("Hip thrust", [.glutes, .hamstrings], "barbell hip thrust"),
        Entry("Glute bridge", [.glutes, .hamstrings], "hip bridge, bridge"),
        Entry("Glute kickback", [.glutes], "cable kickback, donkey kick, hip extension, cable pull through, pull through"),
        Entry("Hip abduction", [.glutes], "abductor, hip abductor, clamshell, band walk, lateral band walk, monster walk"),
        Entry("Hip adduction", [.quads], "adductor, hip adductor, inner thigh, copenhagen plank"),
        Entry("Calf raise", [.calves], "calf, calve, toe raise, heel raise, donkey calf raise, calf press, seated calf"),
        Entry("Jump rope", [.calves], "skipping rope, skip rope, double under"),
        // Core
        Entry("Crunches", [.abs], "crunch, cable crunch, decline crunch, reverse crunch, ab machine, abs, v up"),
        Entry("Bicycle crunches", [.abs, .obliques], "elbow to knee, bicycle crunch"),
        Entry("Sit-ups", [.abs], "jackknife, jack knife, get up sit up, sit up, situp, decline sit up"),
        Entry("Hanging leg raise", [.abs], "hanging pike, hanging knee raise, toes to bar, captains chair, hanging raise"),
        Entry("Leg raise", [.abs], "knee raise, hip raise, leg pull in, leg tuck, knee tuck, pull in, leg lift, flutter kick, scissor kick"),
        Entry("Plank", [.abs, .obliques], "hollow hold, hollow body, l sit"),
        Entry("Dead bug", [.abs], "deadbug, bird dog"),
        Entry("Side plank", [.obliques, .abs], "side bridge"),
        Entry("Ab wheel", [.abs], "fallout, ab roller, ab rollout, rollout, roll out"),
        Entry("Russian twist", [.obliques, .abs], "twist"),
        Entry("Cable woodchop", [.obliques, .abs], "woodchop, wood chop, woodchopper, chopper, pallof press, landmine twist"),
        Entry("Side bend", [.obliques], "windmill, heel touch, heel toucher, side jackknife, oblique, oblique crunch, side crunch"),
        Entry("Mountain climbers", [.abs, .quads], "mountain climber"),
        // Whole body
        Entry("Kettlebell swing", [.glutes, .hamstrings, .lowerBack], "kb swing, swing"),
        Entry("Clean and jerk", [.glutes, .quads, .hamstrings, .frontDelts, .traps, .triceps], "clean and press, clean press"),
        Entry("Push jerk", [.frontDelts, .quads, .triceps, .glutes], "jerk, split jerk, power jerk, kettlebell jerk"),
        Entry("Power clean", [.glutes, .hamstrings, .quads, .traps], "clean, hang clean, clean pull, high pull"),
        Entry("Snatch", [.glutes, .hamstrings, .quads, .traps, .frontDelts], "power snatch, hang snatch"),
        Entry("Thruster", [.quads, .glutes, .frontDelts, .triceps], "wall ball"),
        Entry("Jumps", [.quads, .glutes, .calves], "jump, hop, bound, tuck jump, star jump, jumping jack"),
        Entry("Chest pass", [.midChest, .triceps, .frontDelts], "chest push, chest throw, medicine ball throw"),
        Entry("Burpees", [.quads, .midChest, .abs], "burpee"),
        Entry("Turkish get-up", [.abs, .frontDelts, .glutes], "get up"),
        Entry("Sled push", [.quads, .glutes, .calves], "prowler, sled, sled pull"),
        Entry("Battle ropes", [.frontDelts, .forearms, .abs], "battle rope, battling rope"),
        Entry("Tire flip", [.quads, .glutes, .lowerBack], "sandbag"),
        Entry("Atlas stone", [.lowerBack, .glutes, .hamstrings], "keg load"),
        Entry("Medicine ball slam", [.abs, .lats], "ball slam, med ball slam, sledgehammer, sledge hammer"),
    ]

    /// Equipment and positions. They say how a movement is done, not which one it
    /// is, so in "dumbbell curl over incline bench" the curl decides.
    private static let equipment: Set<String> = [
        "barbell", "dumbbell", "db", "bb", "cable", "machine", "smith", "kettlebell", "kb", "ez", "bar", "band", "bands", "bench", "flat", "incline", "decline",
        "seated", "standing", "lying", "arm", "one", "single",
    ]

    /// Every name, most telling first: movement words count ten times as much.
    private static let index: [(words: [String], entry: Entry)] = {
        let all = Self.all.flatMap { e in e.keys.map { k in (words: words(k), entry: e) } }
        let scored = all.map { k -> (words: [String], entry: Entry, score: Int) in
            var e = k.entry
            e.isLoose = k.words.allSatisfy(equipment.contains)
            let score = k.words.reduce(0) { $0 + $1.count * (equipment.contains($1) ? 1 : 10) }
            return (k.words, e, score)
        }
        return scored.sorted { $0.score > $1.score }.map { ($0.words, $0.entry) }
    }()

    /// The exercise a piece of text is about, or nil if we don't recognise it.
    public static func find(_ text: String) -> Entry? {
        let w = words(normalize(text))
        return index.first { matches(w, $0.words) }?.entry
    }

    /// Nothing but this exercise, numbers and small words. "Chips and dip" isn't.
    static func isOnly(_ e: Entry, in text: String) -> Bool {
        let fine: Set<String> = ["i", "did", "a", "the", "of", "x", "for", "at", "with", "some", "more", "strict", "weighted", "bodyweight", "bw", "body", "weight",
                                 "wide", "narrow", "close", "grip", "neutral", "standing", "seated", "assisted", "straight", "total", "in", "row", "unbroken", "superset", "super", "set",
                                 "sec", "secs", "second", "seconds", "s", "min", "mins", "minute", "minutes", "lb", "lbs", "kg", "hold", "held"]
        let names = Set(e.keys.flatMap(words))
        return words(normalize(text)).allSatisfy { w in fine.contains(w) || names.contains { same(w, $0) } }
    }

    static func isHold(_ name: String) -> Bool { ["Plank", "Side plank", "Wall sit", "Dead hang"].contains(name) }
    static func isBodyweight(_ name: String) -> Bool {
        ["Push-ups", "Incline push-ups", "Diamond push-ups", "Pike push-ups", "Pull-ups", "Chin-ups", "Dips", "Bench dips", "Sit-ups", "Crunches", "Bicycle crunches",
         "Leg raise", "Hanging leg raise", "Burpees", "Mountain climbers", "Ab wheel", "Jump rope"].contains(name)
    }
    /// Counts as reps only when written like "50 squats".
    static func canBeBodyweight(_ name: String) -> Bool {
        ["Squat", "Lunges", "Step-ups", "Calf raise", "Glute bridge", "Back extension", "Russian twist", "Kettlebell swing"].contains(name)
    }

    /// Muscles trained by an exercise, main one first, or nil if unknown.
    public static func muscles(for exercise: String) -> [Muscle]? { find(exercise)?.muscles }

    /// One common exercise per muscle, most useful first, without repeats.
    public static func ideas(for muscles: [Muscle], limit: Int = 3) -> [String] {
        Array(muscles.map(idea).prefix(limit))
    }

    private static func idea(_ m: Muscle) -> String {
        switch m {
        case .upperChest: return "Incline press"
        case .midChest: return "Bench press"
        case .lowerChest: return "Dips"
        case .frontDelts: return "Overhead press"
        case .sideDelts: return "Lateral raise"
        case .rearDelts: return "Reverse fly"
        case .lats: return "Lat pulldown"
        case .traps: return "Shrugs"
        case .lowerBack: return "Back extension"
        case .biceps: return "Curl"
        case .triceps: return "Tricep pushdown"
        case .forearms: return "Wrist curl"
        case .abs: return "Crunches"
        case .obliques: return "Side plank"
        case .quads: return "Squat"
        case .hamstrings: return "Leg curl"
        case .glutes: return "Hip thrust"
        case .calves: return "Calf raise"
        }
    }

    /// "Pull-Ups" and "pull ups" read the same.
    fileprivate static func normalize(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
    }

    private static func words(_ s: String) -> [String] {
        s.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    /// Whole words; "row" and "rows", "crunch" and "crunches" are the same.
    private static func same(_ a: String, _ b: String) -> Bool {
        guard a != b else { return true }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        return long.hasPrefix(short) && ["s", "es"].contains(long.dropFirst(short.count))
    }

    /// All of the name's words, in order. Others may sit between them, so
    /// "close-grip barbell bench press" is still a close-grip bench press.
    private static func matches(_ text: [String], _ key: [String]) -> Bool {
        var next = 0
        for w in text where next < key.count && same(w, key[next]) { next += 1 }
        return next == key.count
    }

    /// Clean display name: "bench 4x8 at 185" → "Bench press".
    public static func displayName(for raw: String) -> String {
        if let e = find(raw) { return e.name }
        // Fall back to the words before the first number.
        let words = raw.split(separator: " ").prefix { !$0.contains(where: \.isNumber) }
        let name = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Exercise" : name.prefix(1).uppercased() + name.dropFirst()
    }
}
