import Foundation
import Observation
import PulseCore

/// The user's own workout splits, kept on this device.
@MainActor
@Observable
final class SplitStore {
    static let shared = SplitStore()

    private(set) var mine: [WorkoutSplit] = []

    @ObservationIgnored private let url: URL = {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("gym-splits.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([WorkoutSplit].self, from: data) { mine = list }
    }

    func split(_ id: String) -> WorkoutSplit? { (mine + WorkoutSplit.readyMade).first { $0.id == id } }

    func isMine(_ id: String) -> Bool { mine.contains { $0.id == id } }

    func save(_ s: WorkoutSplit) {
        if let i = mine.firstIndex(where: { $0.id == s.id }) { mine[i] = s } else { mine.append(s) }
        write()
    }

    func delete(_ id: String) {
        mine.removeAll { $0.id == id }
        write()
    }

    func eraseAll() {
        mine = []
        try? FileManager.default.removeItem(at: url)
    }

    private func write() {
        guard let data = try? JSONEncoder().encode(mine) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
