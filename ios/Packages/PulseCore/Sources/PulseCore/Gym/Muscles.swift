import Foundation

/// Muscle groups shown on the Gym tab. Each group splits into the parts
/// people actually train separately (e.g. shoulders → front, side, rear delts).
public enum MuscleGroup: String, CaseIterable, Codable, Sendable, Identifiable {
    case chest, shoulders, back, arms, core, legs
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .chest: return "Chest"
        case .shoulders: return "Shoulders"
        case .back: return "Back"
        case .arms: return "Arms"
        case .core: return "Core"
        case .legs: return "Legs"
        }
    }

    /// "Log shoulder work".
    public var logLabel: String {
        switch self {
        case .chest: return "Log chest work"
        case .shoulders: return "Log shoulder work"
        case .back: return "Log back work"
        case .arms: return "Log arm work"
        case .core: return "Log core work"
        case .legs: return "Log leg work"
        }
    }

    public var muscles: [Muscle] { Muscle.allCases.filter { $0.group == self } }
}

public enum Muscle: String, CaseIterable, Codable, Sendable, Identifiable {
    case upperChest, midChest, lowerChest
    case frontDelts, sideDelts, rearDelts
    case lats, traps, lowerBack
    case biceps, triceps, forearms
    case abs, obliques
    case quads, hamstrings, glutes, calves

    public var id: String { rawValue }

    public var group: MuscleGroup {
        switch self {
        case .upperChest, .midChest, .lowerChest: return .chest
        case .frontDelts, .sideDelts, .rearDelts: return .shoulders
        case .lats, .traps, .lowerBack: return .back
        case .biceps, .triceps, .forearms: return .arms
        case .abs, .obliques: return .core
        case .quads, .hamstrings, .glutes, .calves: return .legs
        }
    }

    public var name: String {
        switch self {
        case .upperChest: return "Upper chest"
        case .midChest: return "Mid chest"
        case .lowerChest: return "Lower chest"
        case .frontDelts: return "Front delts"
        case .sideDelts: return "Side delts"
        case .rearDelts: return "Rear delts"
        case .lats: return "Lats"
        case .traps: return "Traps & upper back"
        case .lowerBack: return "Lower back"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Forearms"
        case .abs: return "Abs"
        case .obliques: return "Obliques"
        case .quads: return "Quads"
        case .hamstrings: return "Hamstrings"
        case .glutes: return "Glutes"
        case .calves: return "Calves"
        }
    }

    /// Short chip label.
    public var shortName: String { self == .traps ? "Traps" : name }
}

/// Recovery state of a muscle. How long recovery takes depends on the workout
/// (see `RecoveryModel`), so the status is how far along that recovery is.
public enum RecoveryStatus: Int, Comparable, CaseIterable, Sendable {
    case ready = 0, soon, recovering, justTrained
    /// Lifted again while it was still `justTrained`. Never set by progress alone.
    case overworked

    public static func < (a: RecoveryStatus, b: RecoveryStatus) -> Bool { a.rawValue < b.rawValue }

    /// `progress`: 0 right after training, 1 when recovered, nil when never trained.
    public init(progress: Double?) {
        guard let p = progress else { self = .ready; return }
        switch p {
        case ..<(1.0 / 3): self = .justTrained
        case ..<(2.0 / 3): self = .recovering
        case ..<1: self = .soon
        default: self = .ready
        }
    }

    public var label: String {
        switch self {
        case .ready: return "Ready"
        case .soon: return "Ready soon"
        case .recovering: return "Recovering"
        case .justTrained: return "Just trained"
        case .overworked: return "Overworked"
        }
    }
}
