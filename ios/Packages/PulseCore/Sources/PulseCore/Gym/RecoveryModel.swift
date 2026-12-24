import Foundation

/// Estimates how long a muscle takes to recover from one workout.
///
/// What the research supports, and how it is used here:
/// - More work takes longer. In trained men, strength was still down 72 h after
///   8 sets of 10, but back to normal after 8 sets of 3 (Bartolomei 2017). So
///   the estimate grows with the number of sets.
/// - Training to failure adds about 24 to 48 h (Morán-Navarro 2017). So the
///   user's own "how hard was it" rating moves the estimate.
/// - Muscle building after a session is close to normal again by about 36 h
///   (MacDougall 1995), which is the starting point.
/// - Squat, bench and deadlift recovered at a similar pace (Belcher 2019), so
///   there are no made-up differences between muscles.
///
/// The exact numbers below are our own fit to those findings, not a published
/// formula, and people vary a lot. The cardio values are a rule of thumb.
public enum RecoveryModel {
    public static let range: ClosedRange<Double> = 24...96
    /// Workouts that start closer together than this count as one session, so
    /// logging a gym visit in two parts doesn't look like training twice.
    public static let sameSessionHours: Double = 4

    public static func hours(for m: Muscle, in w: GymWorkout) -> Double {
        let sets = w.sets(for: m)
        let lifting = sets > 0 ? min(84, 36 + 4 * sets) : 0
        let minutes = w.cardio.filter { $0.muscles.contains(m) }.reduce(0.0) { $0 + ($1.minutes ?? 30) }
        let cardio: Double = minutes >= 120 ? 48 : minutes >= 60 ? 36 : 24
        let h = max(lifting, cardio) + effort(w.rating)
        return min(range.upperBound, max(range.lowerBound, h))
    }

    /// Hours added or removed for how hard the workout felt (1 to 11).
    static func effort(_ rating: Int?) -> Double {
        switch rating {
        case .some(...4): return -12
        case .some(8...9): return 12
        case .some(10...): return 24
        default: return 0
        }
    }

    public static func effortLabel(_ rating: Int) -> String {
        switch rating {
        case ...2: return "Very easy"
        case 3...4: return "Easy"
        case 5...7: return "Moderate"
        case 8...9: return "Hard"
        case 10: return "Very hard"
        default: return "All out"
        }
    }

    /// Studies behind the estimate, for the "How recovery works" screen.
    public struct Source: Sendable, Identifiable {
        public let id: String
        public let title: String
        public let finding: String
        public var url: URL { URL(string: "https://pubmed.ncbi.nlm.nih.gov/\(id)/")! }
    }

    public static let sources: [Source] = [
        Source(id: "28447186", title: "High-volume and high-intensity lifting compared, 2017",
               finding: "Strength was still reduced 72 hours after 8 sets of 10, but not after 8 sets of 3."),
        Source(id: "28965198", title: "Recovery after training to failure, 2017",
               finding: "Going to failure slowed recovery by up to 24 to 48 hours."),
        Source(id: "8563679", title: "Muscle protein synthesis after lifting, 1995",
               finding: "Muscle building more than doubled at 24 hours and was almost back to normal at 36."),
        Source(id: "30779596", title: "Squat, bench press and deadlift recovery, 2019",
               finding: "All three lifts took a similar time to recover from."),
    ]
}
