import Foundation

/// A workout with an effort rating, for training heart rate can't see well (lifting)
/// or wasn't recording.
public struct EffortSession: Sendable, Hashable {
    public var start: Date
    public var end: Date
    /// 0 (rest) to 10 (all out).
    public var effort: Double
    /// The effort is only a guess, so heart rate wins whenever there is some.
    public var isGuess: Bool
    public init(start: Date, end: Date, effort: Double, isGuess: Bool = false) {
        self.start = start
        self.end = end
        self.effort = effort
        self.isGuess = isGuess
    }
}

public struct FoodIntake: Sendable, Hashable {
    public var time: Date
    public var carbs: Double
    public var protein: Double
    public init(time: Date, carbs: Double, protein: Double) {
        self.time = time
        self.carbs = carbs
        self.protein = protein
    }
}

/// Moves the morning's readiness through the day. See /docs/scores.md §Readiness.
///
///     live = morning · (1 − training) · (1 − awake)
///
/// - training: load since waking, each part fading exponentially (Banister's
///   fatigue term), measured against the user's own usual day.
/// - awake: sleep pressure from the two-process model of sleep.
///
/// Earlier days aren't counted here: overnight HRV and resting HR already show them.
public enum LiveReadiness {
    // Published values.
    /// Time constants of sleep pressure (Daan, Beersma & Borbély 1984).
    public static let wakeTau = 18.2, sleepTau = 4.2
    /// Hours to recover from easy and from very hard work (Stanley et al. 2013).
    public static let easyHours = 24.0, hardHours = 48.0
    /// Grams per kg that count as fully refueled (ISSN 2017).
    public static let carbsPerKg = 1.2, proteinPerKg = 0.3

    // Our own calibration: no study gives these.
    public static let maxTraining = 0.5
    public static let maxAwake = 0.25
    /// Share of training fatigue that eating can remove.
    public static let maxRefuel = 0.2
    /// TRIMP per minute for each point of effort: an hour at 7 of 10 ≈ an hour at 70 % HRR.
    public static let trimpPerEffortMinute = 0.25
    public static let defaultDailyLoad = 60.0, minDailyLoad = 40.0

    struct Impulse { var time: Date; var load: Double; var tau: Double }

    /// Fades to 5 % after the published recovery time (three time constants).
    static func tau(hardness: Double) -> Double {
        (easyHours + (hardHours - easyHours) * ScoreMath.clamp(hardness, 0, 1)) / 3
    }

    static func impulses(hr: [HRPoint], sessions: [EffortSession], profile: HRProfile?, from: Date, to: Date) -> [Impulse] {
        var out: [Impulse] = []
        let points = hr.filter { $0.time >= from && $0.time <= to }.sorted { $0.time < $1.time }
        if let profile {
            let (k1, k2) = profile.sex == .female ? (0.86, 1.67) : (0.64, 1.92)
            for (a, b) in zip(points, points.dropFirst()) {
                let dt = min(StrainScorer.maxIntervalMinutes, b.time.timeIntervalSince(a.time) / 60)
                let x = profile.hrr((a.bpm + b.bpm) / 2)
                guard dt > 0, x >= StrainScorer.minHRR else { continue }
                out.append(Impulse(time: b.time, load: dt * x * k1 * exp(k2 * x), tau: tau(hardness: (x - 0.6) / 0.25)))
            }
        }
        for s in sessions where s.end > from && s.start < to {
            let end = min(s.end, to), minutes = end.timeIntervalSince(max(s.start, from)) / 60
            guard minutes > 0 else { continue }
            let readings = points.filter { $0.time >= s.start && $0.time <= end }.count
            if s.isGuess, profile != nil, Double(readings) >= minutes / 10 { continue }
            // Heart rate already counted part of it: add only what it missed.
            let counted = out.filter { $0.time > s.start && $0.time <= end }.reduce(0) { $0 + $1.load }
            let extra = minutes * s.effort * trimpPerEffortMinute - counted
            if extra > 0 { out.append(Impulse(time: end, load: extra, tau: tau(hardness: (s.effort - 4) / 4))) }
        }
        return out
    }

    /// 0…1: how well food eaten after `time` covers what recovery needs.
    static func refueled(after time: Date, until now: Date, food: [FoodIntake], weightKg: Double) -> Double {
        let eaten = food.filter { $0.time >= time && $0.time <= now }
        let carbs = eaten.reduce(0) { $0 + $1.carbs }, protein = eaten.reduce(0) { $0 + $1.protein }
        return (min(1, carbs / (carbsPerKg * weightKg)) + min(1, protein / (proteinPerKg * weightKg))) / 2
    }

    /// Sleep pressure built up since waking, 0…1. Naps bring it back down.
    public static func pressure(wake: Date, now: Date, naps: [DateInterval]) -> Double {
        var p = 0.0, t = wake
        func awake(_ until: Date) { p = 1 - (1 - p) * exp(-max(0, until.timeIntervalSince(t)) / 3600 / wakeTau) }
        for n in naps.sorted(by: { $0.start < $1.start }) where n.end > t && n.start < now {
            let start = max(n.start, t), end = min(n.end, now)
            awake(start)
            p *= exp(-end.timeIntervalSince(start) / 3600 / sleepTau)
            t = end
        }
        awake(now)
        return p
    }

    public static func usualLoad(_ history: [DayKey: Double], day: DayKey) -> Double {
        let xs = (1...StrainScorer.chronicDays).compactMap { history[day.addingDays(-$0)] }
        return xs.count >= 7 ? max(minDailyLoad, ScoreMath.mean(xs)) : defaultDailyLoad
    }

    static func trainingEffect(_ load: Double) -> Double { maxTraining * (1 - exp(-load / 2)) }

    /// `wake` is nil when last night wasn't recorded; time awake is then left out.
    public static func apply(to morning: ScoreResult, dayStart: Date, wake: Date?, now: Date, hr: [HRPoint], sessions: [EffortSession],
                             food: [FoodIntake], weightKg: Double?, naps: [DateInterval], loadHistory: [DayKey: Double],
                             profile: HRProfile?) -> ScoreResult {
        guard let base = morning.value else { return morning }
        let from = max(wake ?? dayStart, dayStart)
        var out = morning
        func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

        let kg = weightKg ?? 75, usual = usualLoad(loadHistory, day: morning.day)
        var plain = 0.0, fed = 0.0
        for i in impulses(hr: hr, sessions: sessions, profile: profile, from: from, to: now) {
            let left = i.load / usual * exp(-now.timeIntervalSince(i.time) / 3600 / i.tau)
            plain += left
            fed += left * (1 - maxRefuel * refueled(after: i.time, until: now, food: food, weightKg: kg))
        }
        let hours = wake.map { max(0, now.timeIntervalSince($0) / 3600) }
        let awake = wake.map { maxAwake * pressure(wake: $0, now: max($0, now), naps: naps) } ?? 0

        let afterTraining = base * (1 - trainingEffect(fed))
        let value = afterTraining * (1 - awake)
        out.value = round1(value)
        out.extras["morning"] = base
        out.extras["training"] = round1(base * trainingEffect(plain))
        out.extras["refuel"] = round1(base * (trainingEffect(plain) - trainingEffect(fed)))
        out.extras["awake"] = round1(afterTraining - value)
        if let hours { out.extras["hoursAwake"] = round1(hours); out.inputsUsed.append("Time awake") } else { out.missingInputs.append("Time you woke up") }
        if !hr.isEmpty { out.inputsUsed.append("Heart rate since waking") } else { out.missingInputs.append("Daytime heart rate") }
        if !sessions.isEmpty { out.inputsUsed.append("Logged workouts") }
        if !food.isEmpty { out.inputsUsed.append("Food since training") }
        return out
    }
}
